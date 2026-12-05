//
//  ProfileManager.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Dependencies
import Foundation
import GRDB
import SQLiteData

/// Manages profile data persistence using SQLite via SQLiteData.
///
/// The manager observes the profiles table. Each committed change, also a change that iCloud
/// sync writes, reloads `profiles`. Screens read their data with the SQLiteData fetch
/// wrappers. `profiles` is for navigation, which must see a new profile in the same run loop
/// as the write that made it. See "Fetch strategy" in AGENTS.md.
@MainActor @Observable
public final class ProfileManager {
    public var profiles: [Profile] = []

    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    /// Captured at init, so the observation callback on the database queue logs to the same sink.
    @ObservationIgnored @Dependency(\.glistenLog) private var log
    /// Stops the table observation when the manager goes away.
    @ObservationIgnored private var observation: AnyDatabaseCancellable?
    /// Counts the committed changes that the observation saw. Tests read it.
    private(set) var observedChangeCount = 0

    public init() {
        startObservation()
        loadProfiles()
    }

    /// `afterObservationStart` runs between the start of the observation and the first load.
    /// A test writes there to check that no change is missed.
    init(afterObservationStart: () throws -> Void) rethrows {
        startObservation()
        try afterObservationStart()
        loadProfiles()
    }

    // MARK: - Change Observation

    /// Starts before the first load. GRDB sends no initial value, so a change that commits
    /// between a load and a later start would be missed.
    ///
    /// GRDB call: a fetch wrapper delivers its changes later, but navigation reads `profiles`
    /// in the same run loop as a write. Issue #93 replaces this type.
    private func startObservation() {
        let log = log
        observation = DatabaseRegionObservation(tracking: GRDB.Table<Row>(Profile.tableName)).start(
            in: database,
            onError: { error in
                log.error(.database, "The profiles observation stopped.", error: error)
            },
            onChange: { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.databaseChanged()
                }
            }
        )
    }

    private func databaseChanged() {
        observedChangeCount += 1
        loadProfiles()
    }

    // MARK: - Profile Management

    public func addProfile(_ profile: Profile) {
        log.withErrorLogging(.database, "The profile insert failed.") {
            try database.write { db in
                try Profile.insert { profile }.execute(db)
            }
        }
        loadProfiles()
    }

    /// Saves the fields that the edit screen owns. See `updateProfile(id:with:)`.
    /// Other columns, such as the milestone record, do not change. The value in the argument is
    /// ignored for them. A profile that is not in the database is not created.
    public func updateProfile(_ profile: Profile) {
        updateProfile(id: profile.id, with: ProfileEdit(profile))
    }

    public func deleteProfile(_ profile: Profile) {
        log.withErrorLogging(.database, "The profile delete failed.") {
            try database.write { db in
                try Profile.find(profile.id).delete().execute(db)
            }
        }
        loadProfiles()
    }

    public func getProfile(by id: UUID) -> Profile? {
        profiles.first { $0.id == id }
    }

    // MARK: - Event Management

    public func events(for profileID: UUID) -> [BrushingEvent] {
        log.withErrorLogging(.database, "The event read failed. Returns no events.") {
            try database.read { db in
                try BrushingEvent.forProfile(profileID).fetchAll(db)
            }
        } ?? []
    }

    public func addEvent(_ event: BrushingEvent) {
        log.withErrorLogging(.database, "The event insert failed.") {
            try database.write { db in
                try BrushingEvent.insert { event }.execute(db)
            }
        }
    }

    public func updateEvent(_ event: BrushingEvent) {
        log.withErrorLogging(.database, "The event update failed.") {
            try database.write { db in
                try BrushingEvent.upsert { event }.execute(db)
            }
        }
    }

    public func deleteEvent(_ event: BrushingEvent) {
        log.withErrorLogging(.database, "The event delete failed.") {
            try database.write { db in
                try BrushingEvent.find(event.id).delete().execute(db)
            }
        }
    }

    // MARK: - Token Ledger

    public func tokenBalance(for profileID: UUID) -> Int {
        TokenLedger.balance(of: ledgerEntries(for: profileID), log: log)
    }

    public func ledgerEntries(for profileID: UUID) -> [TokenLedgerEntry] {
        log.withErrorLogging(.database, "The ledger read failed. Returns no entries.") {
            try database.read { db in
                try TokenLedgerEntry.forProfile(profileID).fetchAll(db)
            }
        } ?? []
    }

    public func addLedgerEntries(_ entries: [TokenLedgerEntry]) {
        log.withErrorLogging(.database, "The ledger insert failed.") {
            try database.write { db in
                for entry in entries {
                    try TokenLedgerEntry.insert { entry }.execute(db)
                }
            }
        }
    }

    // MARK: - Streak Keeper

    /// The most recent broken streak that a Streak Keeper could repair, if any.
    public func streakKeeperOpportunity(
        for profileID: UUID,
        now: Date,
        calendar: Calendar
    ) -> StreakKeeperCalculations.Opportunity? {
        StreakKeeperCalculations.opportunity(
            events: events(for: profileID),
            referenceDate: now,
            calendar: calendar
        )
    }

    /// Spends tokens on a Streak Keeper and inserts the synthetic events needed to complete the gap day.
    ///
    /// Eligibility and balance are re-checked inside the write transaction. The debit entry is
    /// linked to the first synthetic event. Returns the opportunity that was repaired.
    @discardableResult
    public func redeemStreakKeeper(
        for profileID: UUID,
        now: Date,
        calendar: Calendar
    ) throws -> StreakKeeperCalculations.Opportunity {
        let cost = RewardItem.streakKeeper.cost
        let log = log

        return try database.write { db in
            let allEvents = try BrushingEvent.forProfile(profileID).fetchAll(db)

            guard let opportunity = StreakKeeperCalculations.opportunity(
                events: allEvents,
                referenceDate: now,
                calendar: calendar
            ) else {
                throw RewardError.streakKeeperNotEligible
            }

            let entries = try TokenLedgerEntry.forProfile(profileID).fetchAll(db)
            let balance = TokenLedger.balance(of: entries, log: log)
            guard balance >= cost else {
                throw RewardError.insufficientTokens
            }

            let synthetic = StreakKeeperCalculations.syntheticEvents(
                profileID: profileID,
                for: opportunity,
                existingEvents: allEvents,
                calendar: calendar
            )
            guard !synthetic.isEmpty else {
                throw RewardError.streakKeeperNotEligible
            }

            for event in synthetic {
                try BrushingEvent.insert { event }.execute(db)
            }

            let debit = TokenLedgerEntry(
                profileID: profileID,
                amount: -cost,
                reason: .streakKeeperRedemption,
                timestamp: now,
                brushingEventID: synthetic.first?.id
            )
            try TokenLedgerEntry.insert { debit }.execute(db)

            return opportunity
        }
    }

    // MARK: - Brush Save

    /// Saves a completed brush and the tokens it earns in one write transaction. See
    /// `BrushSave.write(_:now:calendar:in:)`. If a step throws, nothing is written.
    public func saveBrush(_ event: BrushingEvent, now: Date, calendar: Calendar) throws -> BrushSave {
        try database.write { db in
            try BrushSave.write(event, now: now, calendar: calendar, in: db)
        }
    }

    // MARK: - Deep Link

    public func resolve(_ deepLink: DeepLink) -> UUID? {
        switch deepLink {
        case .profileDetail(let identifier):
            if let profileId = UUID(uuidString: identifier),
               let profile = getProfile(by: profileId) {
                return profile.id
            }
            return profiles.first {
                $0.name.caseInsensitiveCompare(identifier) == .orderedSame
            }?.id
        }
    }

    // MARK: - Reload

    /// Reads the profiles again. A restore calls it, so navigation sees the restored
    /// profiles in the same run loop. The observation also reloads them, but later.
    func loadProfiles() {
        log.withErrorLogging(.database, "The profile load failed. The profile list does not change.") {
            profiles = try database.read { db in
                try Profile.inListOrder.fetchAll(db)
            }
        }
    }
}

// MARK: - Profile Edits

/// The profile fields that the edit screen owns. `ProfileManager.updateProfile(id:with:)` writes
/// only these columns.
public struct ProfileEdit: Equatable, Sendable {
    public var name: String
    public var birthday: Date
    public var avatarImageData: Data?
    public var selectedAlbumIdentifier: String?
    public var imageRevealStyle: ImageRevealStyle
    public var tintColor: ProfileColor
    public var brushingReminder: BrushingReminder

    public init(
        name: String,
        birthday: Date,
        avatarImageData: Data?,
        selectedAlbumIdentifier: String?,
        imageRevealStyle: ImageRevealStyle,
        tintColor: ProfileColor,
        brushingReminder: BrushingReminder
    ) {
        self.name = name
        self.birthday = birthday
        self.avatarImageData = avatarImageData
        self.selectedAlbumIdentifier = selectedAlbumIdentifier
        self.imageRevealStyle = imageRevealStyle
        self.tintColor = tintColor
        self.brushingReminder = brushingReminder
    }

    public init(_ profile: Profile) {
        self.init(
            name: profile.name,
            birthday: profile.birthday,
            avatarImageData: profile.avatarImageData,
            selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
            imageRevealStyle: profile.imageRevealStyle,
            tintColor: profile.tintColor,
            brushingReminder: profile.brushingReminder
        )
    }
}

extension ProfileManager {
    /// Writes the edited fields with one `UPDATE` of only those columns. Each other column keeps
    /// its stored value, also a value that changed after the edit screen opened.
    /// Returns the stored profile after the update, or nil when the profile is not in the
    /// database. A deleted profile is not created again.
    @discardableResult
    public func updateProfile(id: UUID, with edit: ProfileEdit) -> Profile? {
        let updated = log.withErrorLogging(.database, "The profile update failed. Returns nil.") {
            try database.write { db in
                try Profile
                    .find(id)
                    .update {
                        $0.name = edit.name
                        $0.birthday = edit.birthday
                        $0.avatarImageData = edit.avatarImageData
                        $0.selectedAlbumIdentifier = edit.selectedAlbumIdentifier
                        $0.imageRevealStyle = edit.imageRevealStyle
                        $0.tintColor = edit.tintColor
                        $0.brushingReminder = edit.brushingReminder
                    }
                    .returning(\.self)
                    .fetchOne(db)
            }
        } ?? nil
        loadProfiles()
        return updated
    }
}

// MARK: - Streak Milestones

extension ProfileManager {
    /// The largest celebrated streak milestone for the profile, and the start day of its streak.
    public func milestoneRecord(for profileID: UUID) -> StreakMilestoneCalculations.Record {
        guard let profile = getProfile(by: profileID) else { return .none }
        return StreakMilestoneCalculations.Record(
            milestone: profile.lastCelebratedMilestone,
            streakStart: profile.celebratedStreakStart
        )
    }

    /// The largest celebrated streak milestone for the profile. 0 when there is none.
    public func lastCelebratedMilestone(for profileID: UUID) -> Int {
        milestoneRecord(for: profileID).milestone
    }

    /// Stores the milestone record for the profile.
    public func setMilestoneRecord(_ record: StreakMilestoneCalculations.Record, for profileID: UUID) {
        log.withErrorLogging(.database, "The milestone record write failed.") {
            try database.write { db in
                try Profile
                    .where { $0.id.eq(profileID) }
                    .update {
                        $0.lastCelebratedMilestone = record.milestone
                        $0.celebratedStreakStart = record.streakStart
                    }
                    .execute(db)
            }
        }
        loadProfiles()
    }
}
