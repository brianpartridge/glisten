//
//  ExportImportTests.swift
//  GlistenCoreTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

/// All rows of the three tables, in a stable order, as the database stores them.
private struct DatabaseContents: Equatable {
    var profiles: [Profile]
    var events: [BrushingEvent]
    var entries: [TokenLedgerEntry]

    static func read() throws -> Self {
        @Dependency(\.defaultDatabase) var database
        return try database.read { db in
            Self(
                profiles: try Profile.order(by: \.id).fetchAll(db),
                events: try BrushingEvent.order(by: \.id).fetchAll(db),
                entries: try TokenLedgerEntry.order(by: \.id).fetchAll(db)
            )
        }
    }
}

/// Fixed dates. Some have milliseconds, which is the precision of the database.
private enum Fixed {
    static let birthday = Date(timeIntervalSince1970: 1_500_000_000)
    static let streakStart = Date(timeIntervalSince1970: 1_763_000_000)
    static let brush1 = Date(timeIntervalSince1970: 1_763_100_000.123)
    static let brush2 = Date(timeIntervalSince1970: 1_763_186_400.987)
    static let keeper = Date(timeIntervalSince1970: 1_763_272_800.5)
    static let redeem = Date(timeIntervalSince1970: 1_763_359_200.042)
}

@MainActor
@Suite(.dependencies { try $0.bootstrapDatabase() })
struct ExportImportTests {
    private let emmaID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    private let noahID = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!

    /// Two profiles with each kind of data that a profile owns.
    @discardableResult
    private func seed(_ manager: ProfileManager) -> (brush: BrushingEvent, keeper: BrushingEvent) {
        manager.addProfile(Profile(
            id: emmaID,
            name: "Emma",
            birthday: Fixed.birthday,
            avatarImageData: Data([0x00, 0xFF, 0x10, 0x80]),
            selectedAlbumIdentifier: "album-1",
            imageRevealStyle: .slideUp,
            tintColor: .purple,
            brushingReminder: BrushingReminder(
                morningEnabled: true, morningHour: 6, morningMinute: 45,
                eveningEnabled: true, eveningHour: 20, eveningMinute: 15
            ),
            usesGeneratedImages: true,
            generatedImageStyle: .sketch
        ))
        manager.setMilestoneRecord(
            StreakMilestoneCalculations.Record(milestone: 7, streakStart: Fixed.streakStart),
            for: emmaID
        )
        manager.addProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))

        let brush = BrushingEvent(
            profileID: emmaID, timestamp: Fixed.brush1, photoLocalIdentifier: "photo-1",
            generatedPhotoLocalIdentifier: "generated-1"
        )
        let keeper = BrushingEvent(profileID: emmaID, timestamp: Fixed.keeper, isStreakKeeper: true)
        manager.addEvent(brush)
        manager.addEvent(BrushingEvent(profileID: emmaID, timestamp: Fixed.brush2))
        manager.addEvent(keeper)
        manager.addEvent(BrushingEvent(profileID: noahID, timestamp: Fixed.brush2))
        manager.addLedgerEntries([
            TokenLedgerEntry(
                profileID: emmaID, amount: 5, reason: .brushSession,
                timestamp: Fixed.brush1, brushingEventID: brush.id
            ),
            TokenLedgerEntry(profileID: emmaID, amount: 10, reason: .streakBonus, timestamp: Fixed.brush2),
            TokenLedgerEntry(
                profileID: emmaID, amount: -12, reason: .streakKeeperRedemption,
                timestamp: Fixed.redeem, brushingEventID: keeper.id
            ),
            TokenLedgerEntry(profileID: noahID, amount: 3, reason: .dailyGoalBonus, timestamp: Fixed.brush2)
        ])
        return (brush, keeper)
    }

    // MARK: - Round trip

    @Test
    func roundTripRestoresEachRowAndColumn() throws {
        let manager = ProfileManager()
        let seeded = seed(manager)
        let before = try DatabaseContents.read()
        #expect(before.profiles.count == 2)
        #expect(before.events.count == 4)
        #expect(before.entries.count == 4)

        let data = try manager.exportData()

        // Change the database, so the import must replace everything.
        manager.addProfile(Profile(name: "Extra", birthday: testBirthday))
        manager.deleteEvent(seeded.keeper)
        manager.setMilestoneRecord(.none, for: emmaID)

        try manager.importProfiles(from: data)

        let after = try DatabaseContents.read()
        #expect(after.profiles == before.profiles)
        #expect(after.events == before.events)
        #expect(after.entries == before.entries)
        #expect(manager.profiles.map(\.name).sorted() == ["Emma", "Noah"])
    }

    @Test
    func roundTripKeepsBalanceStreakKeeperAndMilestone() throws {
        let manager = ProfileManager()
        let seeded = seed(manager)
        let data = try manager.exportData()
        try manager.importProfiles(from: data)

        #expect(manager.tokenBalance(for: emmaID) == 3)
        #expect(manager.tokenBalance(for: noahID) == 3)
        let emmaEvents = manager.events(for: emmaID)
        #expect(emmaEvents.filter(\.isStreakKeeper).map(\.id) == [seeded.keeper.id])
        let links = Set(manager.ledgerEntries(for: emmaID).compactMap(\.brushingEventID))
        #expect(links == [seeded.brush.id, seeded.keeper.id])
        #expect(manager.milestoneRecord(for: emmaID) == StreakMilestoneCalculations.Record(
            milestone: 7,
            streakStart: Fixed.streakStart
        ))
        #expect(manager.milestoneRecord(for: noahID) == .none)
    }

    @Test
    func emptyDatabaseExportImportsToAnEmptyDatabase() throws {
        let manager = ProfileManager()
        let data = try manager.exportData()
        seed(manager)

        try manager.importProfiles(from: data)

        #expect(try DatabaseContents.read() == DatabaseContents(profiles: [], events: [], entries: []))
        #expect(manager.profiles.isEmpty)
    }

    @Test
    func exportIsVersionThreeWithNestedRows() throws {
        let manager = ProfileManager()
        seed(manager)
        let data = try manager.exportData()

        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["formatVersion"] as? Int == 3)
        let profiles = try #require(object["profiles"] as? [[String: Any]])
        let emma = try #require(profiles.first { $0["name"] as? String == "Emma" })
        #expect((emma["brushingEvents"] as? [Any])?.count == 3)
        #expect((emma["tokenLedgerEntries"] as? [Any])?.count == 3)
        #expect(emma["lastCelebratedMilestone"] as? Int == 7)
        #expect(emma["celebratedStreakStart"] as? String == "2025-11-13T02:13:20.000Z")
        #expect(emma["usesGeneratedImages"] as? Bool == true)
        #expect(emma["generatedImageStyle"] as? String == "Sketch")
        let events = try #require(emma["brushingEvents"] as? [[String: Any]])
        #expect(events.compactMap { $0["generatedPhotoLocalIdentifier"] as? String } == ["generated-1"])
        #expect(try ProfileManager.exportProfileCount(in: data) == 2)
    }

    @Test
    func datesRoundToTheNearestMillisecond() throws {
        // A little below the millisecond, as a date read from the database often is.
        let date = Date(timeIntervalSince1970: 1_763_100_000.122_999_9)
        #expect(ExportV2.dateString(from: date) == "2025-11-14T06:00:00.123Z")
        #expect(ExportV2.dateString(from: Date(timeIntervalSince1970: 1_763_100_000)) == "2025-11-14T06:00:00.000Z")
        let nextSecond = Date(timeIntervalSince1970: 1_763_100_000.999_9)
        #expect(ExportV2.dateString(from: nextSecond) == "2025-11-14T06:00:01.000Z")
        let parsed = try #require(ExportV2.date(from: "2025-11-14T06:00:00.123Z"))
        #expect(ExportV2.dateString(from: parsed) == "2025-11-14T06:00:00.123Z")
        #expect(ExportV2.date(from: "2025-11-14") == nil)
    }

    // MARK: - Version 2

    @Test
    func versionTwoFileImportsWithGeneratedImageDefaults() throws {
        let manager = ProfileManager()
        seed(manager)
        let current = try ExportV2.decoder().decode(ExportV3.File.self, from: manager.exportData())
        let emma = try #require(current.profiles.first { $0.id == emmaID })
        let version2 = ExportV2.File(
            formatVersion: 2,
            profiles: [
                ExportV2.ProfileRecord(
                    id: emma.id, name: emma.name, birthday: emma.birthday,
                    avatarImageData: emma.avatarImageData, selectedAlbumIdentifier: emma.selectedAlbumIdentifier,
                    imageRevealStyle: emma.imageRevealStyle, tintColor: emma.tintColor,
                    morningEnabled: emma.morningEnabled, morningHour: emma.morningHour,
                    morningMinute: emma.morningMinute, eveningEnabled: emma.eveningEnabled,
                    eveningHour: emma.eveningHour, eveningMinute: emma.eveningMinute,
                    lastCelebratedMilestone: emma.lastCelebratedMilestone,
                    celebratedStreakStart: emma.celebratedStreakStart,
                    brushingEvents: emma.brushingEvents.map {
                        ExportV2.EventRecord(
                            id: $0.id, timestamp: $0.timestamp,
                            photoLocalIdentifier: $0.photoLocalIdentifier, isStreakKeeper: $0.isStreakKeeper
                        )
                    },
                    tokenLedgerEntries: []
                )
            ]
        )
        let data = try ExportV2.encoder().encode(version2)

        try manager.importProfiles(from: data)

        let contents = try DatabaseContents.read()
        let profile = try #require(contents.profiles.first)
        #expect(contents.profiles.count == 1)
        #expect(profile.name == "Emma")
        #expect(profile.usesGeneratedImages == false)
        #expect(profile.generatedImageStyle == .animation)
        #expect(contents.events.count == 3)
        #expect(contents.events.allSatisfy { $0.generatedPhotoLocalIdentifier == nil })
        #expect(contents.events.compactMap(\.photoLocalIdentifier) == ["photo-1"])
    }

    // MARK: - Legacy format

    @Test
    func legacyFileImportsProfilesAndEventsWithAnEmptyLedger() throws {
        let manager = ProfileManager()
        seed(manager)
        let legacyID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C0")!
        let eventID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
        let legacy = [
            LegacyProfile(
                id: legacyID, name: "Legacy", birthday: Fixed.birthday, avatarImageData: nil,
                selectedAlbumIdentifier: "album-2", imageRevealStyle: "Flip", tintColor: "Green",
                brushingEvents: [LegacyBrushingEvent(id: eventID, timestamp: Fixed.brush1, photoLocalIdentifier: nil)],
                brushingReminder: LegacyBrushingReminder(
                    morningEnabled: true, morningHour: 8, morningMinute: 5,
                    eveningEnabled: false, eveningHour: 19, eveningMinute: 0
                )
            )
        ]
        let data = try JSONEncoder().encode(legacy)
        #expect(try ProfileManager.exportProfileCount(in: data) == 1)

        try manager.importProfiles(from: data)

        let contents = try DatabaseContents.read()
        #expect(contents.entries.isEmpty)
        #expect(contents.events.map(\.id) == [eventID])
        #expect(contents.events.first?.isStreakKeeper == false)
        let profile = try #require(contents.profiles.first)
        #expect(contents.profiles.count == 1)
        #expect(profile.name == "Legacy")
        #expect(profile.imageRevealStyle == .flip)
        #expect(profile.tintColor == .green)
        #expect(profile.selectedAlbumIdentifier == "album-2")
        #expect(profile.brushingReminder.morningEnabled)
        #expect(profile.brushingReminder.morningHour == 8)
        #expect(profile.lastCelebratedMilestone == 0)
        #expect(profile.celebratedStreakStart == nil)
    }

    @Test(.dependencies { $0.date.now = testNow })
    func legacyProfileWithoutBirthdayUsesTheDateDependency() throws {
        let json = """
        {"id": "00000000-0000-0000-0000-0000000000D0", "name": "No Birthday",
         "imageRevealStyle": "Bubbles", "tintColor": "Blue", "brushingEvents": []}
        """
        let profile = try JSONDecoder().decode(LegacyProfile.self, from: Data(json.utf8))
        #expect(profile.birthday == testNow)
    }

    // MARK: - Failures change nothing

    @Test
    func corruptFileChangesNothing() throws {
        let manager = ProfileManager()
        seed(manager)
        let before = try DatabaseContents.read()

        #expect(throws: (any Error).self) {
            try manager.importProfiles(from: Data("not json".utf8))
        }
        #expect(throws: (any Error).self) {
            try manager.importProfiles(from: Data(#"{"formatVersion": 2, "profiles": [{"id": 1}]}"#.utf8))
        }

        #expect(try DatabaseContents.read() == before)
        #expect(manager.profiles.count == 2)
    }

    @Test
    func failedInsertRollsBackTheDelete() throws {
        let manager = ProfileManager()
        seed(manager)
        let before = try DatabaseContents.read()

        // The file decodes, but its ledger entry links to an event that does not exist.
        // The foreign key fails after the delete and some inserts.
        var file = try ExportV2.decoder().decode(ExportV3.File.self, from: manager.exportData())
        file.profiles[0].tokenLedgerEntries[0].brushingEventID = UUID()
        let data = try ExportV2.encoder().encode(file)

        #expect(throws: DatabaseError.self) {
            try manager.importProfiles(from: data)
        }
        #expect(try DatabaseContents.read() == before)
    }

    @Test
    func unknownLedgerReasonRollsBack() throws {
        let manager = ProfileManager()
        seed(manager)
        let before = try DatabaseContents.read()

        var file = try ExportV2.decoder().decode(ExportV3.File.self, from: manager.exportData())
        file.profiles[0].tokenLedgerEntries[0].reason = "futureReason"
        let data = try ExportV2.encoder().encode(file)

        #expect(throws: ExportImportError.unknownLedgerReason("futureReason")) {
            try manager.importProfiles(from: data)
        }
        #expect(try DatabaseContents.read() == before)
    }

    @Test
    func newerFormatVersionIsRejected() throws {
        let manager = ProfileManager()
        seed(manager)
        let before = try DatabaseContents.read()
        let data = Data(#"{"formatVersion": 4, "somethingNew": []}"#.utf8)

        #expect(throws: ExportFile.FormatError.unsupportedVersion(4)) {
            try ProfileManager.exportProfileCount(in: data)
        }
        #expect(throws: ExportFile.FormatError.unsupportedVersion(4)) {
            try manager.importProfiles(from: data)
        }
        #expect(throws: ExportFile.FormatError.notAnExportFile) {
            try ProfileManager.exportProfileCount(in: Data("42".utf8))
        }
        #expect(try DatabaseContents.read() == before)
    }
}

// MARK: - Read failure

/// The database has no tables, so each read fails.
@MainActor
@Suite(.dependencies { $0.defaultDatabase = try DatabaseQueue() })
struct ExportReadFailureTests {
    @Test
    func failingReadMakesTheExportThrow() {
        var manager: ProfileManager?
        withKnownIssue {
            manager = ProfileManager()
        }
        #expect(throws: DatabaseError.self) {
            try manager?.exportData()
        }
    }
}
