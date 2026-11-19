//
//  ProfileManager.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Dependencies
import Foundation
import IssueReporting
import SQLiteData

/// Manages profile data persistence using SQLite via SQLiteData.
@MainActor @Observable
public final class ProfileManager {
    public var profiles: [Profile] = []

    @ObservationIgnored @Dependency(\.defaultDatabase) private var database

    public init() {
        loadProfiles()
    }

    // MARK: - Profile Management

    public func addProfile(_ profile: Profile) {
        withErrorReporting {
            try database.write { db in
                try Profile.insert { profile }.execute(db)
            }
        }
        loadProfiles()
    }

    /// Saves the profile. The stored milestone record does not change, because callers such as
    /// the edit screen build a new `Profile` value with the defaults. Use
    /// `setMilestoneRecord(_:for:)` to change it.
    public func updateProfile(_ profile: Profile) {
        var profile = profile
        if let stored = getProfile(by: profile.id) {
            profile.lastCelebratedMilestone = stored.lastCelebratedMilestone
            profile.celebratedStreakStart = stored.celebratedStreakStart
        }
        withErrorReporting {
            try database.write { db in
                try Profile.upsert { profile }.execute(db)
            }
        }
        loadProfiles()
    }

    public func deleteProfile(_ profile: Profile) {
        withErrorReporting {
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
        withErrorReporting {
            try database.read { db in
                try BrushingEvent
                    .where { $0.profileID.eq(profileID) }
                    .order { $0.timestamp.desc() }
                    .fetchAll(db)
            }
        } ?? []
    }

    public func allEvents() -> [BrushingEvent] {
        withErrorReporting {
            try database.read { db in
                try BrushingEvent.order { $0.timestamp.desc() }.fetchAll(db)
            }
        } ?? []
    }

    public func addEvent(_ event: BrushingEvent) {
        withErrorReporting {
            try database.write { db in
                try BrushingEvent.insert { event }.execute(db)
            }
        }
    }

    public func updateEvent(_ event: BrushingEvent) {
        withErrorReporting {
            try database.write { db in
                try BrushingEvent.upsert { event }.execute(db)
            }
        }
    }

    public func deleteEvent(_ event: BrushingEvent) {
        withErrorReporting {
            try database.write { db in
                try BrushingEvent.find(event.id).delete().execute(db)
            }
        }
    }

    // MARK: - Token Ledger

    public func tokenBalance(for profileID: UUID) -> Int {
        let entries = ledgerEntries(for: profileID)
        return max(0, entries.reduce(0) { $0 + $1.amount })
    }

    public func ledgerEntries(for profileID: UUID) -> [TokenLedgerEntry] {
        withErrorReporting {
            try database.read { db in
                try TokenLedgerEntry
                    .where { $0.profileID.eq(profileID) }
                    .order { $0.timestamp.desc() }
                    .fetchAll(db)
            }
        } ?? []
    }

    public func addLedgerEntries(_ entries: [TokenLedgerEntry]) {
        withErrorReporting {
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
        now: Date = Date(),
        calendar: Calendar = .current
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
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> StreakKeeperCalculations.Opportunity {
        let cost = RewardItem.streakKeeper.cost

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
            let balance = max(0, entries.reduce(0) { $0 + $1.amount })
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

    public func exportData() throws -> Data {
        let allProfiles = profiles
        let allEvts = allEvents()

        let exports = allProfiles.map { profile -> LegacyProfile in
            let profileEvents = allEvts
                .filter { $0.profileID == profile.id }
                .map { LegacyBrushingEvent(id: $0.id, timestamp: $0.timestamp, photoLocalIdentifier: $0.photoLocalIdentifier) }
            return LegacyProfile(
                id: profile.id,
                name: profile.name,
                birthday: profile.birthday,
                avatarImageData: profile.avatarImageData,
                selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
                imageRevealStyle: profile.imageRevealStyle.rawValue,
                tintColor: profile.tintColor.rawValue,
                brushingEvents: profileEvents,
                brushingReminder: LegacyBrushingReminder(
                    morningEnabled: profile.brushingReminder.morningEnabled,
                    morningHour: profile.brushingReminder.morningHour,
                    morningMinute: profile.brushingReminder.morningMinute,
                    eveningEnabled: profile.brushingReminder.eveningEnabled,
                    eveningHour: profile.brushingReminder.eveningHour,
                    eveningMinute: profile.brushingReminder.eveningMinute
                )
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        return try encoder.encode(exports)
    }

    public func importProfiles(from data: Data) throws {
        let imported = try JSONDecoder().decode([LegacyProfile].self, from: data)

        try database.write { db in
            try Profile.delete().execute(db)
            for legacy in imported {
                let profile = Profile(
                    id: legacy.id,
                    name: legacy.name,
                    birthday: legacy.birthday,
                    avatarImageData: legacy.avatarImageData,
                    selectedAlbumIdentifier: legacy.selectedAlbumIdentifier,
                    imageRevealStyle: ImageRevealStyle(rawValue: legacy.imageRevealStyle) ?? .bubbles,
                    tintColor: ProfileColor(rawValue: legacy.tintColor) ?? .blue,
                    brushingReminder: BrushingReminder(
                        morningEnabled: legacy.brushingReminder.morningEnabled,
                        morningHour: legacy.brushingReminder.morningHour,
                        morningMinute: legacy.brushingReminder.morningMinute,
                        eveningEnabled: legacy.brushingReminder.eveningEnabled,
                        eveningHour: legacy.brushingReminder.eveningHour,
                        eveningMinute: legacy.brushingReminder.eveningMinute
                    )
                )
                try Profile.insert { profile }.execute(db)
                for event in legacy.brushingEvents {
                    let brushingEvent = BrushingEvent(
                        id: event.id,
                        profileID: legacy.id,
                        timestamp: event.timestamp,
                        photoLocalIdentifier: event.photoLocalIdentifier
                    )
                    try BrushingEvent.insert { brushingEvent }.execute(db)
                }
            }
        }
        loadProfiles()
    }

    // MARK: - Private

    private func loadProfiles() {
        withErrorReporting {
            profiles = try database.read { db in
                try Profile.fetchAll(db)
            }
        }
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
        withErrorReporting {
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
