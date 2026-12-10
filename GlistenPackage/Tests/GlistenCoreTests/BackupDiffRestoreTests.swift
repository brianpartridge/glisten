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

/// Counts each insert, update, and delete on each synced table with temporary triggers. The
/// restore tests and the transfer screen tests read the log with `writeLog(in:)`.
func installWriteCounter(in database: any DatabaseWriter) throws {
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

/// The writes that `installWriteCounter(in:)` counted, in order: "<table> <kind> <id>".
func writeLog(in database: any DatabaseWriter) throws -> [String] {
    try database.read { db in
        try String.fetchAll(db, sql: "SELECT tableName || ' ' || kind || ' ' || rowID FROM writeLog ORDER BY seq")
    }
}

private enum Fixed {
    static let birthday = Date(timeIntervalSince1970: 1_500_000_000)
    static let brush1 = Date(timeIntervalSince1970: 1_763_100_000.123)
    static let brush2 = Date(timeIntervalSince1970: 1_763_186_400.987)
    static let brush3 = Date(timeIntervalSince1970: 1_763_272_800.5)
}

@MainActor
@Suite(.tags(.io), .dependencies {
    $0.fileSystem = RealFileSystem()
    $0.uuid = .incrementing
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

    private func seed() {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: Fixed.birthday, selectedAlbumIdentifier: "album-1"))
        insertProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))
        insertEvent(BrushingEvent(id: event1ID, profileID: emmaID, timestamp: Fixed.brush1, photoLocalIdentifier: "photo-1"))
        insertEvent(BrushingEvent(id: event2ID, profileID: noahID, timestamp: Fixed.brush2))
        insertLedgerEntries([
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

    private func writeBackup(in directory: TemporaryDirectory) throws -> URL {
        try DataTransfer.writeBackup(
            of: currentDatabase,
            to: directory.url.appending(path: "Source.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    private func importBackup(
        _ package: URL,
        in directory: TemporaryDirectory,
        forceAllRows: Bool = false
    ) throws {
        try DataTransfer.importBackup(
            at: package,
            into: currentDatabase,
            workDir: directory.url.appending(path: "Work"),
            safetyBackupDirectory: directory.url.appending(path: "Safety"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1",
            forceAllRows: forceAllRows
        )
    }

    private func installWriteCounter() throws {
        try GlistenCoreTests.installWriteCounter(in: database)
    }

    private func writeLog() throws -> [String] {
        try GlistenCoreTests.writeLog(in: database)
    }

    // MARK: - Package

    @Test
    func packageRestoreInsertsUpdatesAndDeletesRows() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        seed()
        let package = try writeBackup(in: directory)

        // After the backup: a new profile, a renamed profile, a deleted event.
        insertProfile(Profile(id: liamID, name: "Liam", birthday: Fixed.birthday))
        insertEvent(BrushingEvent(id: event3ID, profileID: liamID, timestamp: Fixed.brush3))
        _ = updateProfile(id: emmaID, with: ProfileEdit(
            name: "Emma B",
            birthday: Fixed.birthday,
            avatarImageData: nil,
            selectedAlbumIdentifier: "album-1",
            imageRevealStyle: .bubbles,
            tintColor: .blue,
            brushingReminder: .default
        ))
        deleteEvent(try #require(storedEvents(for: noahID).first))

        try importBackup(package, in: directory)

        #expect(try storedProfiles().map(\.name).sorted() == ["Emma", "Noah"])
        #expect(Set(try database.read { try BrushingEvent.fetchAll($0) }.map(\.id)) == [event1ID, event2ID])
        let entries = try database.read { try TokenLedgerEntry.fetchAll($0) }
        #expect(Set(entries.map(\.id)) == [entry1ID, entry2ID])
    }

    @Test
    func packageRestoreWritesOnlyTheRowsThatDiffer() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        seed()
        let package = try writeBackup(in: directory)

        _ = updateProfile(id: noahID, with: ProfileEdit(
            name: "Noah B",
            birthday: Fixed.birthday,
            avatarImageData: nil,
            selectedAlbumIdentifier: nil,
            imageRevealStyle: .bubbles,
            tintColor: .blue,
            brushingReminder: .default
        ))
        insertProfile(Profile(id: liamID, name: "Liam", birthday: Fixed.birthday))
        try installWriteCounter()

        try importBackup(package, in: directory)

        #expect(try writeLog() == [
            "profiles UPDATE \(noahID.uuidString.lowercased())",
            "profiles DELETE \(liamID.uuidString.lowercased())"
        ])
    }

    @Test
    func packageRestoreOfTheSameDataWritesNothing() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        seed()
        let package = try writeBackup(in: directory)
        try installWriteCounter()

        try importBackup(package, in: directory)

        #expect(try writeLog().isEmpty)
    }

    @Test
    func packageRestoreLinksALedgerEntryToAnEventThatItInsertsAgain() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        seed()
        let package = try writeBackup(in: directory)

        // The delete sets the link of entry 1 to NULL.
        deleteEvent(try #require(storedEvents(for: emmaID).first))
        let unlinked = try database.read { try TokenLedgerEntry.find(entry1ID).fetchOne($0) }
        #expect(unlinked?.brushingEventID == nil)

        try importBackup(package, in: directory)

        let entry = try database.read { try TokenLedgerEntry.find(entry1ID).fetchOne($0) }
        #expect(entry?.brushingEventID == event1ID)
        #expect(storedEvents(for: emmaID).map(\.id) == [event1ID])
    }

    @Test
    func packageRestoreClearsALinkToAnEventThatTheBackupDoesNotHave() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        seed()
        let package = try writeBackup(in: directory)

        // After the backup, entry 2 links to a new event.
        insertEvent(BrushingEvent(id: event3ID, profileID: noahID, timestamp: Fixed.brush3))
        try database.write { db in
            try TokenLedgerEntry.find(entry2ID).update { $0.brushingEventID = #bind(event3ID) }.execute(db)
        }

        try importBackup(package, in: directory)

        let entry = try database.read { try TokenLedgerEntry.find(entry2ID).fetchOne($0) }
        #expect(entry != nil)
        #expect(entry?.brushingEventID == nil)
        #expect(storedEvents(for: noahID).map(\.id) == [event2ID])
    }

    @Test
    func packageRestoreWritesOnlyTheAlbumSelectionsThatDiffer() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        seed()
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
        let package = try writeBackup(in: directory)

        try database.write { db in
            try ProfileAlbumSelection.find(changed).update { $0.cloudIdentifier = #bind(nil) }.execute(db)
            try ProfileAlbumSelection.find(removed).delete().execute(db)
            try ProfileAlbumSelection.insert {
                ProfileAlbumSelection(id: added, profileID: emmaID, localIdentifier: "album-3")
            }
            .execute(db)
        }
        try installWriteCounter()

        try importBackup(package, in: directory)

        #expect(Set(try writeLog()) == [
            "profileAlbumSelections UPDATE \(changed.uuidString.lowercased())",
            "profileAlbumSelections INSERT \(removed.uuidString.lowercased())",
            "profileAlbumSelections DELETE \(added.uuidString.lowercased())"
        ])
        let selections = try database.read { try ProfileAlbumSelection.order(by: \.id).fetchAll($0) }
        #expect(Set(selections.map(\.id)) == [changed, removed, unchanged])
        #expect(selections.first { $0.id == changed }?.cloudIdentifier == "cloud-1")
    }

    // MARK: - Force all rows

    private func id(_ uuid: UUID) -> String { uuid.uuidString.lowercased() }

    /// "Force all rows to iCloud" writes each row, also each row that is equal to its live row.
    /// Each write fires the sync triggers, so each row uploads again.
    @Test
    func forcedPackageRestoreOfTheSameDataWritesEachRow() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        seed()
        let selectionID = UUID(-41)
        try database.write { db in
            try ProfileAlbumSelection.insert {
                ProfileAlbumSelection(id: selectionID, profileID: emmaID, localIdentifier: "album-1", createdAt: Fixed.brush1)
            }
            .execute(db)
        }
        let package = try writeBackup(in: directory)
        let before = try database.read { db in
            (
                try Profile.order(by: \.id).fetchAll(db),
                try ProfileAlbumSelection.order(by: \.id).fetchAll(db),
                try BrushingEvent.order(by: \.id).fetchAll(db),
                try TokenLedgerEntry.order(by: \.id).fetchAll(db)
            )
        }
        try installWriteCounter()

        try importBackup(package, in: directory, forceAllRows: true)

        // An upsert of an existing row is an UPDATE.
        #expect(Set(try writeLog()) == [
            "profiles UPDATE \(id(emmaID))",
            "profiles UPDATE \(id(noahID))",
            "profileAlbumSelections UPDATE \(id(selectionID))",
            "brushingEvents UPDATE \(id(event1ID))",
            "brushingEvents UPDATE \(id(event2ID))",
            "tokenLedgerEntries UPDATE \(id(entry1ID))",
            "tokenLedgerEntries UPDATE \(id(entry2ID))"
        ])
        #expect(try writeLog().count == 7)
        let after = try database.read { db in
            (
                try Profile.order(by: \.id).fetchAll(db),
                try ProfileAlbumSelection.order(by: \.id).fetchAll(db),
                try BrushingEvent.order(by: \.id).fetchAll(db),
                try TokenLedgerEntry.order(by: \.id).fetchAll(db)
            )
        }
        #expect(after.0.map(RestoreComparison.normalized) == before.0.map(RestoreComparison.normalized))
        #expect(after.1.map(RestoreComparison.normalized) == before.1.map(RestoreComparison.normalized))
        #expect(after.2.map(RestoreComparison.normalized) == before.2.map(RestoreComparison.normalized))
        #expect(after.3.map(RestoreComparison.normalized) == before.3.map(RestoreComparison.normalized))
    }

    /// The same changes as `packageRestoreWritesOnlyTheRowsThatDiffer`, with and without the
    /// toggle. Off, the restore writes 2 rows. On, it writes each row of the backup and deletes
    /// the same rows.
    @Test(arguments: [false, true])
    func packageRestoreCountsTheWritesWithTheToggle(forceAllRows: Bool) throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        seed()
        let package = try writeBackup(in: directory)
        _ = updateProfile(id: noahID, with: ProfileEdit(
            name: "Noah B",
            birthday: Fixed.birthday,
            avatarImageData: nil,
            selectedAlbumIdentifier: nil,
            imageRevealStyle: .bubbles,
            tintColor: .blue,
            brushingReminder: .default
        ))
        insertProfile(Profile(id: liamID, name: "Liam", birthday: Fixed.birthday))
        try installWriteCounter()

        try importBackup(package, in: directory, forceAllRows: forceAllRows)

        let log = try writeLog()
        if forceAllRows {
            #expect(log.count == 7)
            #expect(Set(log) == [
                "profiles UPDATE \(id(emmaID))",
                "profiles UPDATE \(id(noahID))",
                "brushingEvents UPDATE \(id(event1ID))",
                "brushingEvents UPDATE \(id(event2ID))",
                "tokenLedgerEntries UPDATE \(id(entry1ID))",
                "tokenLedgerEntries UPDATE \(id(entry2ID))",
                "profiles DELETE \(id(liamID))"
            ])
        } else {
            #expect(log == [
                "profiles UPDATE \(id(noahID))",
                "profiles DELETE \(id(liamID))"
            ])
        }
        #expect(try storedProfiles().map(\.name).sorted() == ["Emma", "Noah"])
    }

    // MARK: - JSON

    @Test
    func jsonRestoreOfTheSameDataWritesNothing() throws {
        seed()
        let data = try DataTransfer.exportData(from: currentDatabase)
        try installWriteCounter()

        try DataTransfer.importExport(data)

        #expect(try writeLog().isEmpty)
    }

    @Test
    func jsonRestoreUpdatesChangedRowsAndDeletesMissingRows() throws {
        seed()
        let data = try DataTransfer.exportData(from: currentDatabase)

        try database.write { db in
            try BrushingEvent.find(event1ID).update { $0.photoLocalIdentifier = #bind("photo-2") }.execute(db)
        }
        insertProfile(Profile(id: liamID, name: "Liam", birthday: Fixed.birthday))
        try installWriteCounter()

        try DataTransfer.importExport(data)

        #expect(try writeLog() == [
            "brushingEvents UPDATE \(event1ID.uuidString.lowercased())",
            "profiles DELETE \(liamID.uuidString.lowercased())"
        ])
        #expect(storedEvents(for: emmaID).first?.photoLocalIdentifier == "photo-1")
    }
}
