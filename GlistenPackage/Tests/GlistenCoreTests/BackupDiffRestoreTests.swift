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

    private let emmaID = UUID(-1)
    private let noahID = UUID(-2)
    private let liamID = UUID(-3)
    private let event1ID = UUID(-11)
    private let event2ID = UUID(-12)
    private let event3ID = UUID(-13)
    private let entry1ID = UUID(-21)
    private let entry2ID = UUID(-22)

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
        try DataTransfer.writeBackup(
            of: currentDatabase,
            to: directory.url.appending(path: "Source.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    private func importBackup(_ manager: ProfileManager, _ package: URL, in directory: TemporaryDirectory) throws {
        try DataTransfer.importBackup(
            at: package,
            into: currentDatabase,
            workDir: directory.url.appending(path: "Work"),
            safetyBackupDirectory: directory.url.appending(path: "Safety"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    /// Counts each insert, update, and delete on each synced table with temporary triggers.
    private func installWriteCounter() throws {
        try database.write { db in
            try db.execute(sql: "CREATE TEMP TABLE writeLog (seq INTEGER PRIMARY KEY AUTOINCREMENT, tableName TEXT, kind TEXT, rowID TEXT)")
            for table in GlistenSync.tableNames {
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

        #expect(try storedProfiles().map(\.name).sorted() == ["Emma", "Noah"])
        #expect(Set(try database.read { try BrushingEvent.fetchAll($0) }.map(\.id)) == [event1ID, event2ID])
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

    @Test
    func packageRestoreWritesOnlyTheAlbumSelectionsThatDiffer() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let manager = ProfileManager()
        seed(manager)
        let changed = UUID(-31)
        let removed = UUID(-32)
        let added = UUID(-33)
        let unchanged = UUID(-34)
        try database.write { db in
            try ProfileAlbumSelection.insert {
                ProfileAlbumSelection(
                    id: changed, profileID: emmaID, localIdentifier: "album-1", cloudIdentifier: "cloud-1", createdAt: Fixed.brush1
                )
                ProfileAlbumSelection(id: removed, profileID: noahID, localIdentifier: "album-2")
                ProfileAlbumSelection(
                    id: unchanged, profileID: noahID, localIdentifier: "smart", smartAlbumSubtype: 203, createdAt: Fixed.brush2
                )
            }
            .execute(db)
        }
        let package = try writeBackup(manager, in: directory)

        try database.write { db in
            try ProfileAlbumSelection.find(changed).update { $0.cloudIdentifier = #bind(nil) }.execute(db)
            try ProfileAlbumSelection.find(removed).delete().execute(db)
            try ProfileAlbumSelection.insert {
                ProfileAlbumSelection(id: added, profileID: emmaID, localIdentifier: "album-3")
            }
            .execute(db)
        }
        try installWriteCounter()

        try importBackup(manager, package, in: directory)

        #expect(Set(try writeLog()) == [
            "profileAlbumSelections UPDATE \(changed.uuidString.lowercased())",
            "profileAlbumSelections INSERT \(removed.uuidString.lowercased())",
            "profileAlbumSelections DELETE \(added.uuidString.lowercased())"
        ])
        let selections = try database.read { try ProfileAlbumSelection.order(by: \.id).fetchAll($0) }
        #expect(Set(selections.map(\.id)) == [changed, removed, unchanged])
        #expect(selections.first { $0.id == changed }?.cloudIdentifier == "cloud-1")
    }

    // MARK: - JSON

    @Test
    func jsonRestoreOfTheSameDataWritesNothing() throws {
        let manager = ProfileManager()
        seed(manager)
        let data = try DataTransfer.exportData(from: currentDatabase)
        try installWriteCounter()

        try DataTransfer.importExport(data)

        #expect(try writeLog().isEmpty)
    }

    @Test
    func jsonRestoreUpdatesChangedRowsAndDeletesMissingRows() throws {
        let manager = ProfileManager()
        seed(manager)
        let data = try DataTransfer.exportData(from: currentDatabase)

        try database.write { db in
            try BrushingEvent.find(event1ID).update { $0.photoLocalIdentifier = #bind("photo-2") }.execute(db)
        }
        manager.addProfile(Profile(id: liamID, name: "Liam", birthday: Fixed.birthday))
        try installWriteCounter()

        try DataTransfer.importExport(data)

        #expect(try writeLog() == [
            "brushingEvents UPDATE \(event1ID.uuidString.lowercased())",
            "profiles DELETE \(liamID.uuidString.lowercased())"
        ])
        #expect(manager.events(for: emmaID).first?.photoLocalIdentifier == "photo-1")
    }
}
