//
//  BackupDiffRestoreTests.swift
//  GlistenCoreTests
//
//  The restore writes only the rows that differ, so iCloud sync sends only real changes.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

private enum Fixed {
    static let birthday = Date(timeIntervalSince1970: 1_500_000_000)
    static let brush1 = Date(timeIntervalSince1970: 1_763_100_000.123)
    static let brush2 = Date(timeIntervalSince1970: 1_763_186_400.987)
    static let brush3 = Date(timeIntervalSince1970: 1_763_272_800.5)
}

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct BackupDiffRestoreTests {
    @Dependency(\.defaultDatabase) private var database

    private let emmaID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    private let noahID = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
    private let liamID = UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!
    private let event1ID = UUID(uuidString: "00000000-0000-0000-0000-0000000000E1")!
    private let event2ID = UUID(uuidString: "00000000-0000-0000-0000-0000000000E2")!
    private let event3ID = UUID(uuidString: "00000000-0000-0000-0000-0000000000E3")!
    private let entry1ID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!
    private let entry2ID = UUID(uuidString: "00000000-0000-0000-0000-0000000000F2")!

    private func seed(_ manager: ProfileManager) {
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: Fixed.birthday, selectedAlbumIdentifier: "album-1"))
        manager.addProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))
        manager.addEvent(BrushingEvent(id: event1ID, profileID: emmaID, timestamp: Fixed.brush1, photoLocalIdentifier: "photo-1"))
        manager.addEvent(BrushingEvent(id: event2ID, profileID: noahID, timestamp: Fixed.brush2))
        manager.addLedgerEntries([
            TokenLedgerEntry(
                id: entry1ID,
                profileID: emmaID,
                amount: 5,
                reason: .brushSession,
                timestamp: Fixed.brush1,
                brushingEventID: event1ID
            ),
            TokenLedgerEntry(id: entry2ID, profileID: noahID, amount: 3, reason: .dailyGoalBonus, timestamp: Fixed.brush2)
        ])
    }

    private func writeBackup(_ manager: ProfileManager, in directory: TemporaryDirectory) throws -> URL {
        try manager.writeBackup(
            to: directory.url.appending(path: "Source.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    private func importBackup(_ manager: ProfileManager, _ package: URL, in directory: TemporaryDirectory) throws {
        try manager.importBackup(
            at: package,
            workDir: directory.url.appending(path: "Work"),
            safetyBackupDirectory: directory.url.appending(path: "Safety"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    /// Counts each insert, update, and delete on the three tables with temporary triggers.
    private func installWriteCounter() throws {
        try database.write { db in
            try db.execute(sql: "CREATE TEMP TABLE writeLog (seq INTEGER PRIMARY KEY AUTOINCREMENT, tableName TEXT, kind TEXT, rowID TEXT)")
            for table in ["profiles", "brushingEvents", "tokenLedgerEntries"] {
                for kind in ["INSERT", "UPDATE", "DELETE"] {
                    let row = kind == "DELETE" ? "OLD" : "NEW"
                    try db.execute(sql: """
                        CREATE TEMP TRIGGER "count_\(table)_\(kind)" AFTER \(kind) ON "\(table)"
                        BEGIN
                            INSERT INTO writeLog (tableName, kind, rowID) VALUES ('\(table)', '\(kind)', \(row)."id");
                        END
                        """)
                }
            }
        }
    }

    private func writeLog() throws -> [String] {
        try database.read { db in
            try String.fetchAll(db, sql: "SELECT tableName || ' ' || kind || ' ' || rowID FROM writeLog ORDER BY seq")
        }
    }

    // MARK: - Package

    @Test
    func packageRestoreInsertsUpdatesAndDeletesRows() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: directory)

        // After the backup: a new profile, a renamed profile, a deleted event.
        manager.addProfile(Profile(id: liamID, name: "Liam", birthday: Fixed.birthday))
        manager.addEvent(BrushingEvent(id: event3ID, profileID: liamID, timestamp: Fixed.brush3))
        _ = manager.updateProfile(id: emmaID, with: ProfileEdit(
            name: "Emma B",
            birthday: Fixed.birthday,
            avatarImageData: nil,
            selectedAlbumIdentifier: "album-1",
            imageRevealStyle: .bubbles,
            tintColor: .blue,
            brushingReminder: .default
        ))
        manager.deleteEvent(try #require(manager.events(for: noahID).first))

        try importBackup(manager, package, in: directory)

        #expect(manager.profiles.map(\.name).sorted() == ["Emma", "Noah"])
        #expect(manager.allEvents().map(\.id).sorted { $0.uuidString < $1.uuidString } == [event1ID, event2ID])
        let entries = try database.read { try TokenLedgerEntry.fetchAll($0) }
        #expect(Set(entries.map(\.id)) == [entry1ID, entry2ID])
    }

    @Test
    func packageRestoreWritesOnlyTheRowsThatDiffer() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: directory)

        _ = manager.updateProfile(id: noahID, with: ProfileEdit(
            name: "Noah B",
            birthday: Fixed.birthday,
            avatarImageData: nil,
            selectedAlbumIdentifier: nil,
            imageRevealStyle: .bubbles,
            tintColor: .blue,
            brushingReminder: .default
        ))
        manager.addProfile(Profile(id: liamID, name: "Liam", birthday: Fixed.birthday))
        try installWriteCounter()

        try importBackup(manager, package, in: directory)

        #expect(try writeLog() == [
            "profiles UPDATE \(noahID.uuidString.lowercased())",
            "profiles DELETE \(liamID.uuidString.lowercased())"
        ])
    }

    @Test
    func packageRestoreOfTheSameDataWritesNothing() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: directory)
        try installWriteCounter()

        try importBackup(manager, package, in: directory)

        #expect(try writeLog().isEmpty)
    }

    @Test
    func packageRestoreLinksALedgerEntryToAnEventThatItInsertsAgain() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: directory)

        // The delete sets the link of entry 1 to NULL.
        manager.deleteEvent(try #require(manager.events(for: emmaID).first))
        let unlinked = try database.read { try TokenLedgerEntry.find(entry1ID).fetchOne($0) }
        #expect(unlinked?.brushingEventID == nil)

        try importBackup(manager, package, in: directory)

        let entry = try database.read { try TokenLedgerEntry.find(entry1ID).fetchOne($0) }
        #expect(entry?.brushingEventID == event1ID)
        #expect(manager.events(for: emmaID).map(\.id) == [event1ID])
    }

    @Test
    func packageRestoreClearsALinkToAnEventThatTheBackupDoesNotHave() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: directory)

        // After the backup, entry 2 links to a new event.
        manager.addEvent(BrushingEvent(id: event3ID, profileID: noahID, timestamp: Fixed.brush3))
        try database.write { db in
            try TokenLedgerEntry.find(entry2ID).update { $0.brushingEventID = #bind(event3ID) }.execute(db)
        }

        try importBackup(manager, package, in: directory)

        let entry = try database.read { try TokenLedgerEntry.find(entry2ID).fetchOne($0) }
        #expect(entry != nil)
        #expect(entry?.brushingEventID == nil)
        #expect(manager.events(for: noahID).map(\.id) == [event2ID])
    }

    // MARK: - JSON

    @Test
    func jsonRestoreOfTheSameDataWritesNothing() throws {
        let manager = ProfileManager()
        seed(manager)
        let data = try manager.exportData()
        try installWriteCounter()

        try manager.importProfiles(from: data)

        #expect(try writeLog().isEmpty)
    }

    @Test
    func jsonRestoreUpdatesChangedRowsAndDeletesMissingRows() throws {
        let manager = ProfileManager()
        seed(manager)
        let data = try manager.exportData()

        try database.write { db in
            try BrushingEvent.find(event1ID).update { $0.photoLocalIdentifier = #bind("photo-2") }.execute(db)
        }
        manager.addProfile(Profile(id: liamID, name: "Liam", birthday: Fixed.birthday))
        try installWriteCounter()

        try manager.importProfiles(from: data)

        #expect(try writeLog() == [
            "brushingEvents UPDATE \(event1ID.uuidString.lowercased())",
            "profiles DELETE \(liamID.uuidString.lowercased())"
        ])
        #expect(manager.events(for: emmaID).first?.photoLocalIdentifier == "photo-1")
    }
}
