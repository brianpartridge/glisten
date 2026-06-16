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

    public func updateProfile(_ profile: Profile) {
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
        (try? database.read { db in
            try BrushingEvent
                .where { $0.profileID.eq(profileID) }
                .order { $0.timestamp.desc() }
                .fetchAll(db)
        }) ?? []
    }

    public func allEvents() -> [BrushingEvent] {
        (try? database.read { db in
            try BrushingEvent.order { $0.timestamp.desc() }.fetchAll(db)
        }) ?? []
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
