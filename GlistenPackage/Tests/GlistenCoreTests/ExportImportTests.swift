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
@Suite(.tags(.io), .dependencies {
    $0.fileSystem = RealFileSystem()
    $0.uuid = .incrementing
    try $0.bootstrapDatabase()
})
struct ExportImportTests {
    private let emmaID = UUID(-1)
    private let noahID = UUID(-2)

    /// Two profiles with each kind of data that a profile owns.
    @discardableResult
    private func seed() -> (brush: BrushingEvent, keeper: BrushingEvent) {
        insertProfile(Profile(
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
            )
        ))
        setMilestoneRecord(
            StreakMilestoneCalculations.Record(milestone: 7, streakStart: Fixed.streakStart),
            for: emmaID
        )
        insertProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))

        let brush = BrushingEvent(id: UUID(-1001), profileID: emmaID, timestamp: Fixed.brush1, photoLocalIdentifier: "photo-1")
        let keeper = BrushingEvent(id: UUID(-1002), profileID: emmaID, timestamp: Fixed.keeper, isStreakKeeper: true)
        insertEvent(brush)
        insertEvent(BrushingEvent.Draft(profileID: emmaID, timestamp: Fixed.brush2))
        insertEvent(keeper)
        insertEvent(BrushingEvent.Draft(profileID: noahID, timestamp: Fixed.brush2))
        insertLedgerEntries([
            TokenLedgerEntry(
                id: UUID(-1005),
                profileID: emmaID, amount: 5, reason: .brushSession,
                timestamp: Fixed.brush1, brushingEventID: brush.id
            ),
            TokenLedgerEntry(id: UUID(-1006), profileID: emmaID, amount: 10, reason: .streakBonus, timestamp: Fixed.brush2),
            TokenLedgerEntry(
                id: UUID(-1007),
                profileID: emmaID, amount: -12, reason: .streakKeeperRedemption,
                timestamp: Fixed.redeem, brushingEventID: keeper.id
            ),
            TokenLedgerEntry(id: UUID(-1008), profileID: noahID, amount: 3, reason: .dailyGoalBonus, timestamp: Fixed.brush2)
        ])
        return (brush, keeper)
    }

    // MARK: - Round trip

    @Test
    func roundTripRestoresEachRowAndColumn() throws {
        let seeded = seed()
        let before = try DatabaseContents.read()
        #expect(before.profiles.count == 2)
        #expect(before.events.count == 4)
        #expect(before.entries.count == 4)

        let data = try DataTransfer.exportData(from: currentDatabase)

        // Change the database, so the import must replace everything.
        insertProfile(Profile(id: UUID(-1009), name: "Extra", birthday: testBirthday))
        deleteEvent(seeded.keeper)
        setMilestoneRecord(.none, for: emmaID)

        try DataTransfer.importExport(data)

        let after = try DatabaseContents.read()
        #expect(after.profiles == before.profiles)
        #expect(after.events == before.events)
        #expect(after.entries == before.entries)
        #expect(try storedProfiles().map(\.name).sorted() == ["Emma", "Noah"])
    }

    @Test
    func roundTripKeepsBalanceStreakKeeperAndMilestone() throws {
        let seeded = seed()
        let data = try DataTransfer.exportData(from: currentDatabase)
        try DataTransfer.importExport(data)

        #expect(storedTokenBalance(for: emmaID) == 3)
        #expect(storedTokenBalance(for: noahID) == 3)
        let emmaEvents = storedEvents(for: emmaID)
        #expect(emmaEvents.filter(\.isStreakKeeper).map(\.id) == [seeded.keeper.id])
        let links = Set(storedLedgerEntries(for: emmaID).compactMap(\.brushingEventID))
        #expect(links == [seeded.brush.id, seeded.keeper.id])
        #expect(milestoneRecord(for: emmaID) == StreakMilestoneCalculations.Record(
            milestone: 7,
            streakStart: Fixed.streakStart
        ))
        #expect(milestoneRecord(for: noahID) == .none)
    }

    @Test
    func importGivesTheProfileCountOfTheFile() throws {
        seed()
        let data = try DataTransfer.exportData(from: currentDatabase)
        insertProfile(Profile(id: UUID(-1010), name: "Extra", birthday: testBirthday))

        let result = try DataTransfer.importExport(data)

        #expect(result.profileCount == 2)
        #expect(try storedProfiles().count == 2)
    }

    @Test
    func emptyDatabaseExportImportsToAnEmptyDatabase() throws {
        let data = try DataTransfer.exportData(from: currentDatabase)
        seed()

        try DataTransfer.importExport(data)

        #expect(try DatabaseContents.read() == DatabaseContents(profiles: [], events: [], entries: []))
        #expect(try storedProfiles().isEmpty)
    }

    @Test
    func exportIsVersionTwoWithNestedRows() throws {
        seed()
        let data = try DataTransfer.exportData(from: currentDatabase)

        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["formatVersion"] as? Int == 2)
        let profiles = try #require(object["profiles"] as? [[String: Any]])
        let emma = try #require(profiles.first { $0["name"] as? String == "Emma" })
        #expect((emma["brushingEvents"] as? [Any])?.count == 3)
        #expect((emma["tokenLedgerEntries"] as? [Any])?.count == 3)
        #expect(emma["lastCelebratedMilestone"] as? Int == 7)
        #expect(emma["celebratedStreakStart"] as? String == "2025-11-13T02:13:20.000Z")
        #expect(try DataTransfer.exportProfileCount(in: data) == 2)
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

    // MARK: - Legacy format

    @Test
    func legacyFileImportsProfilesAndEventsWithAnEmptyLedger() throws {
        seed()
        let legacyID = UUID(-3)
        let eventID = UUID(-4)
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
        #expect(try DataTransfer.exportProfileCount(in: data) == 1)

        try DataTransfer.importExport(data)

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

    /// The legacy format is older than any new case, so it keeps its old fallbacks.
    @Test
    func legacyFileWithUnknownTextsGetsTheOldFallbacks() throws {
        let legacy = [
            LegacyProfile(
                id: UUID(-3), name: "Legacy", birthday: Fixed.birthday, avatarImageData: nil,
                selectedAlbumIdentifier: nil, imageRevealStyle: "Sparkle", tintColor: "Teal",
                brushingEvents: [],
                brushingReminder: LegacyBrushingReminder(
                    morningEnabled: false, morningHour: 7, morningMinute: 0,
                    eveningEnabled: false, eveningHour: 19, eveningMinute: 0
                )
            )
        ]

        try DataTransfer.importExport(try JSONEncoder().encode(legacy))

        let profile = try #require(try DatabaseContents.read().profiles.first)
        #expect(profile.imageRevealStyle == .bubbles)
        #expect(profile.tintColor == .blue)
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
        seed()
        let before = try DatabaseContents.read()

        #expect(throws: (any Error).self) {
            try DataTransfer.importExport(Data("not json".utf8))
        }
        #expect(throws: (any Error).self) {
            try DataTransfer.importExport(Data(#"{"formatVersion": 2, "profiles": [{"id": 1}]}"#.utf8))
        }

        #expect(try DatabaseContents.read() == before)
        #expect(allProfiles().count == 2)
    }

    @Test
    func ledgerLinkToAnUnknownEventIsRejected() throws {
        seed()
        let before = try DatabaseContents.read()

        // The file decodes, but its ledger entry links to an event that does not exist.
        var file = try ExportV2.decoder().decode(ExportV2.File.self, from: DataTransfer.exportData(from: currentDatabase))
        let missing = UUID(-5)
        file.profiles[0].tokenLedgerEntries[0].brushingEventID = missing
        let data = try ExportV2.encoder().encode(file)

        #expect(throws: ExportImportError.ledgerEventMissing(missing)) {
            try DataTransfer.importExport(data)
        }
        #expect(try DatabaseContents.read() == before)
    }

    /// The file does not have an event that the live database has, and a ledger entry in the
    /// file links to that event. The insert of the entry would succeed, then the delete of the
    /// event would set the link to NULL with no error. The import must reject the file.
    @Test
    func ledgerLinkToAnEventThatOnlyTheLiveDatabaseHasIsRejected() throws {
        let seeded = seed()
        let before = try DatabaseContents.read()

        var file = try ExportV2.decoder().decode(ExportV2.File.self, from: DataTransfer.exportData(from: currentDatabase))
        let emma = try #require(file.profiles.firstIndex { $0.id == emmaID })
        file.profiles[emma].brushingEvents.removeAll { $0.id == seeded.keeper.id }
        #expect(file.profiles[emma].tokenLedgerEntries.contains { $0.brushingEventID == seeded.keeper.id })
        let data = try ExportV2.encoder().encode(file)

        #expect(throws: ExportImportError.ledgerEventMissing(seeded.keeper.id)) {
            try DataTransfer.importExport(data)
        }
        #expect(try DatabaseContents.read() == before)
    }

    /// Each duplicate is of a row that is already in the database, so a write would update the
    /// row with no error. The import must reject the file before any write.
    @Test
    func duplicateIDsOfExistingRowsAreRejected() throws {
        seed()
        let before = try DatabaseContents.read()
        let file = try ExportV2.decoder().decode(ExportV2.File.self, from: DataTransfer.exportData(from: currentDatabase))
        let emma = try #require(file.profiles.firstIndex { $0.id == emmaID })
        let noah = try #require(file.profiles.firstIndex { $0.id == noahID })

        var profiles = file
        profiles.profiles.append(file.profiles[emma])
        var events = file
        let event = try #require(file.profiles[emma].brushingEvents.first)
        events.profiles[noah].brushingEvents.append(event)
        var entries = file
        let entry = try #require(file.profiles[emma].tokenLedgerEntries.first { $0.brushingEventID == nil })
        entries.profiles[noah].tokenLedgerEntries.append(entry)

        #expect(throws: ExportImportError.duplicateProfileID(emmaID)) {
            try DataTransfer.importExport(ExportV2.encoder().encode(profiles))
        }
        #expect(throws: ExportImportError.duplicateEventID(event.id)) {
            try DataTransfer.importExport(ExportV2.encoder().encode(events))
        }
        #expect(throws: ExportImportError.duplicateLedgerEntryID(entry.id)) {
            try DataTransfer.importExport(ExportV2.encoder().encode(entries))
        }
        #expect(try DatabaseContents.read() == before)
    }

    @Test
    func legacyDuplicateIDsOfExistingRowsAreRejected() throws {
        let seeded = seed()
        let before = try DatabaseContents.read()
        let profiles = try DatabaseContents.read().profiles
        func legacy(_ profile: Profile, events: [LegacyBrushingEvent]) -> LegacyProfile {
            LegacyProfile(
                id: profile.id, name: profile.name, birthday: profile.birthday, avatarImageData: nil,
                selectedAlbumIdentifier: nil, imageRevealStyle: "Bubbles", tintColor: "Blue",
                brushingEvents: events,
                brushingReminder: LegacyBrushingReminder(
                    morningEnabled: false, morningHour: 7, morningMinute: 0,
                    eveningEnabled: false, eveningHour: 19, eveningMinute: 0
                )
            )
        }
        let emma = try #require(profiles.first { $0.id == emmaID })
        let noah = try #require(profiles.first { $0.id == noahID })
        let event = LegacyBrushingEvent(id: seeded.brush.id, timestamp: Fixed.brush1, photoLocalIdentifier: nil)

        #expect(throws: ExportImportError.duplicateProfileID(emmaID)) {
            try DataTransfer.importExport(JSONEncoder().encode([legacy(emma, events: []), legacy(emma, events: [])]))
        }
        #expect(throws: ExportImportError.duplicateEventID(seeded.brush.id)) {
            try DataTransfer.importExport(JSONEncoder().encode([
                legacy(emma, events: [event]), legacy(noah, events: [event])
            ]))
        }
        #expect(try DatabaseContents.read() == before)
    }

    /// A newer app version can write a text that this version does not know. The import keeps
    /// the text of the file. Issue #118.
    @Test
    func unknownEnumTextsAreKept() throws {
        seed()
        var file = try ExportV2.decoder().decode(ExportV2.File.self, from: DataTransfer.exportData(from: currentDatabase))
        file.profiles[0].imageRevealStyle = "Sparkle"
        file.profiles[0].tintColor = "Teal"
        file.profiles[0].tokenLedgerEntries[0].reason = "futureReason"
        let data = try ExportV2.encoder().encode(file)

        try DataTransfer.importExport(data)

        let profile = try #require(storedProfile(file.profiles[0].id))
        #expect(profile.imageRevealStyle == .unknown("Sparkle"))
        #expect(profile.tintColor == .unknown("Teal"))
        let entry = try #require(storedLedgerEntries(for: profile.id).first { $0.id == file.profiles[0].tokenLedgerEntries[0].id })
        #expect(entry.reason == .unknown("futureReason"))
        #expect(try DataTransfer.exportData(from: currentDatabase) == data)
    }

    @Test
    func newerFormatVersionIsRejected() throws {
        seed()
        let before = try DatabaseContents.read()
        let data = Data(#"{"formatVersion": 3, "somethingNew": []}"#.utf8)

        #expect(throws: ExportFile.FormatError.unsupportedVersion(3)) {
            try DataTransfer.exportProfileCount(in: data)
        }
        #expect(throws: ExportFile.FormatError.unsupportedVersion(3)) {
            try DataTransfer.importExport(data)
        }
        #expect(throws: ExportFile.FormatError.notAnExportFile) {
            try DataTransfer.exportProfileCount(in: Data("42".utf8))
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
        #expect(throws: DatabaseError.self) {
            try DataTransfer.exportData(from: currentDatabase)
        }
    }
}
