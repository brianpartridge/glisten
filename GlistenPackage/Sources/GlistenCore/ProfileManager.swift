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
                try BrushingEvent
                    .where { $0.profileID.eq(profileID) }
                    .order { $0.timestamp.desc() }
                    .fetchAll(db)
            }
        } ?? []
    }

    public func allEvents() -> [BrushingEvent] {
        log.withErrorLogging(.database, "The read of all events failed. Returns no events.") {
            try database.read { db in
                try BrushingEvent.order { $0.timestamp.desc() }.fetchAll(db)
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
        Self.balance(of: ledgerEntries(for: profileID), log: log)
    }

    /// The sum of the amounts, and at least 0. If a sum overflows `Int`, the ledger is bad:
    /// this logs an error and gives 0, so nothing can be spent and the app does not stop. A bad
    /// ledger can come from iCloud sync or a restore, so it is a runtime error.
    nonisolated static func balance(of entries: [TokenLedgerEntry], log: GlistenLog) -> Int {
        var sum = 0
        for entry in entries {
            let (next, overflow) = sum.addingReportingOverflow(entry.amount)
            guard !overflow else {
                log.error(
                    .database,
                    "Token ledger sum overflow. Using a balance of 0.",
                    privateDetail: "profile \(entry.profileID)"
                )
                return 0
            }
            sum = next
        }
        return max(0, sum)
    }

    public func ledgerEntries(for profileID: UUID) -> [TokenLedgerEntry] {
        log.withErrorLogging(.database, "The ledger read failed. Returns no entries.") {
            try database.read { db in
                try TokenLedgerEntry
                    .where { $0.profileID.eq(profileID) }
                    .order { $0.timestamp.desc() }
                    .fetchAll(db)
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
            let allEvents = try BrushingEvent
                .where { $0.profileID.eq(profileID) }
                .fetchAll(db)

            guard let opportunity = StreakKeeperCalculations.opportunity(
                events: allEvents,
                referenceDate: now,
                calendar: calendar
            ) else {
                throw RewardError.streakKeeperNotEligible
            }

            let entries = try TokenLedgerEntry
                .where { $0.profileID.eq(profileID) }
                .fetchAll(db)
            let balance = Self.balance(of: entries, log: log)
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

    // MARK: - Import / Export

    /// Exports all profiles, events, and token ledger entries in export format version 2.
    ///
    /// The reads run in one transaction, so the file is a consistent snapshot. A read error is
    /// thrown, so a failed read never gives a file with missing data.
    public func exportData() throws -> Data {
        let file = try database.read { db in
            try ExportV2.File.snapshot(db)
        }
        return try ExportV2.encoder().encode(file)
    }

    /// The number of profiles in an export file of any supported format. Throws if the file
    /// is not a valid export.
    public nonisolated static func exportProfileCount(in data: Data) throws -> Int {
        try ExportFile.decode(data).profileCount
    }

    /// Replaces all profiles, events, and token ledger entries with the contents of the file.
    ///
    /// Reads export format version 2 and the legacy format (a bare array of profiles). The
    /// file is decoded before the write, and the write is one transaction, so an error leaves
    /// the database unchanged. The transaction first writes a safety backup of the current
    /// data into `safetyBackupDirectory`, then the restore. So no sync write can commit between
    /// the backup and the restore, and the sync engine can keep running: the restore changes
    /// go to iCloud through the normal path. If that backup fails, nothing changes. If the
    /// restore fails, the backup file stays.
    /// - Returns: The URL of the safety backup.
    @discardableResult
    public func importProfiles(
        from data: Data,
        safetyBackupDirectory: URL,
        now: Date,
        appVersion: String,
        appBuild: String
    ) throws -> URL {
        let file = try ExportFile.decode(data)
        if case .v2(let v2) = file {
            try ExportV2.validateLedger(v2)
        }
        let safetyBackup = try BackupPackage.restoreWithSafetyBackup(
            of: database,
            in: safetyBackupDirectory,
            now: now,
            appVersion: appVersion,
            appBuild: appBuild
        ) { db in
            try file.replaceAll(in: db)
        }
        loadProfiles()
        return safetyBackup
    }

    // MARK: - Backup Packages

    /// Writes a backup package of all data to `packageURL`. The package must not exist.
    /// - Returns: `packageURL`.
    @discardableResult
    public func writeBackup(
        to packageURL: URL,
        now: Date,
        appVersion: String,
        appBuild: String
    ) throws -> URL {
        try BackupPackage.write(
            from: database,
            to: packageURL,
            now: now,
            appVersion: appVersion,
            appBuild: appBuild
        )
    }

    /// Checks a backup package and gives the facts that the import confirmation shows.
    /// The package is not changed. Temporary files go into `workDir` and are removed.
    public nonisolated static func inspectBackup(at packageURL: URL, workDir: URL) throws -> BackupSummary {
        try BackupPackage.stage(packageURL, in: workDir).summary
    }

    /// Replaces all profiles, events, and token ledger entries with the contents of a backup
    /// package.
    ///
    /// The package is checked and read before any change. Then one write transaction first
    /// writes a safety backup of the current data into `safetyBackupDirectory`, then the
    /// replacement. So no sync write can commit between the backup and the restore, and the
    /// sync engine can keep running. If that backup fails, nothing changes. An error rolls the
    /// transaction back and leaves the database unchanged. The backup file then stays.
    /// - Returns: The URL of the safety backup.
    @discardableResult
    public func importBackup(
        at packageURL: URL,
        workDir: URL,
        safetyBackupDirectory: URL,
        now: Date,
        appVersion: String,
        appBuild: String
    ) throws -> URL {
        let staged = try BackupPackage.stage(packageURL, in: workDir)
        let safetyBackup = try BackupPackage.restoreWithSafetyBackup(
            of: database,
            in: safetyBackupDirectory,
            now: now,
            appVersion: appVersion,
            appBuild: appBuild
        ) { db in
            try BackupPackage.replaceAll(with: staged, in: db)
        }
        loadProfiles()
        return safetyBackup
    }

    // MARK: - Automatic Backups

    /// Writes an automatic backup into `directory` when the newest one is 24 hours old or
    /// older, then keeps only the newest 7. A database with no profiles gets no automatic
    /// backup, so empty backups never push out good ones.
    ///
    /// The cached `profiles` can be stale: a sync delete can commit before the observation
    /// reloads the cache. So the decision uses the profile count in the manifest of the new
    /// backup. An empty backup is removed, and the old backups are pruned only after a
    /// backup with profiles is kept.
    /// - Returns: The URL of the new backup, or nil when no backup was due or the database
    ///   had no profiles.
    @discardableResult
    public func writeAutomaticBackupIfDue(
        in directory: URL,
        now: Date,
        appVersion: String,
        appBuild: String
    ) throws -> URL? {
        guard BackupPackage.isAutomaticBackupDue(in: directory, now: now) else { return nil }
        let backup = try BackupPackage.writeSafetyBackup(
            of: database,
            in: directory,
            now: now,
            appVersion: appVersion,
            appBuild: appBuild,
            prefix: BackupPackage.automaticBackupPrefix,
            keep: nil
        )
        let manifest: BackupManifest
        do {
            manifest = try BackupPackage.readManifest(in: backup)
        } catch {
            // A backup that cannot be read must not push out good ones.
            try? FileManager.default.removeItem(at: backup)
            throw error
        }
        guard manifest.profileCount > 0 else {
            try FileManager.default.removeItem(at: backup)
            return nil
        }
        try? BackupPackage.pruneSafetyBackups(
            in: directory,
            keep: BackupPackage.automaticBackupLimit,
            prefix: BackupPackage.automaticBackupPrefix,
            keeping: backup
        )
        return backup
    }

    /// `Documents/Automatic Backups`. The Files app shows it, so a parent can restore it.
    public nonisolated static var defaultAutomaticBackupDirectory: URL {
        URL.documentsDirectory.appending(path: "Automatic Backups", directoryHint: .isDirectory)
    }

    // MARK: - Private

    private func loadProfiles() {
        log.withErrorLogging(.database, "The profile load failed. The profile list does not change.") {
            profiles = try database.read { db in
                try Profile.fetchAll(db)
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
