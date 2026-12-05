//
//  BackupPackageTests.swift
//  GlistenCoreTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

/// The columns and rows of one table, as text from SQLite `quote()`, so each value is compared
/// as the database stores it.
private struct TableDump: Equatable {
    var columns: [String]
    var rows: [String]
}

/// Every table except the migration table, with every column from `PRAGMA table_info`.
private func dumpTables(_ reader: any DatabaseReader) throws -> [String: TableDump] {
    try reader.read { db in
        let tables = try String.fetchAll(db, sql: """
            SELECT name FROM sqlite_master
            WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name != 'grdb_migrations'
            ORDER BY name
            """)
        var result: [String: TableDump] = [:]
        for table in tables {
            let columns = try String.fetchAll(
                db,
                sql: "SELECT name FROM pragma_table_info('\(table)') ORDER BY cid"
            )
            let row = columns.map { "quote(\"\($0)\")" }.joined(separator: " || '|' || ")
            let rows = try String.fetchAll(db, sql: "SELECT \(row) FROM \"\(table)\" ORDER BY id")
            result[table] = TableDump(columns: columns, rows: rows)
        }
        return result
    }
}

private enum Fixed {
    static let birthday = Date(timeIntervalSince1970: 1_500_000_000)
    static let streakStart = Date(timeIntervalSince1970: 1_763_000_000)
    static let brush1 = Date(timeIntervalSince1970: 1_763_100_000.123)
    static let brush2 = Date(timeIntervalSince1970: 1_763_186_400.987)
    static let keeper = Date(timeIntervalSince1970: 1_763_272_800.5)
    static let redeem = Date(timeIntervalSince1970: 1_763_359_200.042)
}

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct BackupPackageTests {
    @Dependency(\.defaultDatabase) private var database

    private let emmaID = UUID(-1)
    // The id must hold a letter, so idsThatDifferOnlyInCaseAreRejected can change its case.
    private let noahID = UUID(-0xB)

    /// Two profiles with each kind of data: an avatar, a milestone record, a Streak Keeper
    /// event, and ledger entries that link to events.
    private func seed(_ manager: ProfileManager) {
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
            )
        ))
        manager.setMilestoneRecord(
            StreakMilestoneCalculations.Record(milestone: 7, streakStart: Fixed.streakStart),
            for: emmaID
        )
        manager.addProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))

        let brush = BrushingEvent(
            profileID: emmaID, timestamp: Fixed.brush1,
            photoLocalIdentifier: "photo-1", photoCloudIdentifier: "cloud-photo-1"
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
        // ProfileManager has no album selection write yet (issue #96, phase 3).
        do {
            try database.write { db in
                try ProfileAlbumSelection.insert {
                    ProfileAlbumSelection(
                        id: UUID(-31), profileID: emmaID, localIdentifier: "album-1", cloudIdentifier: "cloud-album-1",
                        createdAt: Fixed.brush1
                    )
                    ProfileAlbumSelection(id: UUID(-32), profileID: noahID, localIdentifier: "smart-1", smartAlbumSubtype: 203)
                }
                .execute(db)
            }
        } catch {
            Issue.record(error)
        }
    }

    private func writeBackup(
        _ manager: ProfileManager,
        in directory: TemporaryDirectory,
        name: String = "Source.glistenbackup"
    ) throws -> URL {
        try DataTransfer.writeBackup(
            of: currentDatabase,
            to: directory.url.appending(path: name),
            now: testNow,
            appVersion: "1.2",
            appBuild: "34"
        )
    }

    private struct Folders {
        let root: TemporaryDirectory
        var work: URL { root.url.appending(path: "Work") }
        var safety: URL { root.url.appending(path: "Safety") }
    }

    @discardableResult
    private func importBackup(
        _ manager: ProfileManager,
        _ package: URL,
        folders: Folders,
        now: Date = testNow
    ) throws -> URL {
        try DataTransfer.importBackup(
            at: package,
            into: currentDatabase,
            workDir: folders.work,
            safetyBackupDirectory: folders.safety,
            now: now,
            appVersion: "1.2",
            appBuild: "34"
        ).safetyBackup
    }

    private func readManifest(_ package: URL) throws -> BackupManifest {
        try JSONDecoder().decode(
            BackupManifest.self,
            from: Data(contentsOf: package.appending(path: BackupPackage.manifestFilename))
        )
    }

    /// Updates the hash in the manifest to match the database, then applies `change`.
    private func rewriteManifest(_ package: URL, _ change: (inout BackupManifest) -> Void = { _ in }) throws {
        var manifest = try readManifest(package)
        manifest.databaseSHA256 = try BackupPackage.sha256(of: package.appending(path: BackupPackage.databaseFilename))
        change(&manifest)
        try JSONEncoder().encode(manifest)
            .write(to: package.appending(path: BackupPackage.manifestFilename))
    }

    /// Runs `sql` on the package database, then updates the hash in the manifest.
    private func tamper(
        _ package: URL,
        foreignKeys: Bool = true,
        sql: String,
        manifest change: (inout BackupManifest) -> Void = { _ in }
    ) throws {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = foreignKeys
        let queue = try DatabaseQueue(
            path: package.appending(path: BackupPackage.databaseFilename).path,
            configuration: configuration
        )
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: sql)
        }
        try queue.close()
        try rewriteManifest(package, change)
    }

    /// Expects that an import of `package` throws `expected` and changes nothing.
    private func expectRejected(
        _ package: URL,
        _ expected: BackupPackageError,
        manager: ProfileManager,
        folders: Folders,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let before = try dumpTables(database)
        #expect(throws: expected, sourceLocation: sourceLocation) {
            try DataTransfer.inspectBackup(at: package, workDir: folders.work)
        }
        #expect(throws: expected, sourceLocation: sourceLocation) {
            try importBackup(manager, package, folders: folders)
        }
        #expect(try dumpTables(database) == before, sourceLocation: sourceLocation)
        #expect(!FileManager.default.fileExists(atPath: folders.safety.path), sourceLocation: sourceLocation)
    }

    // MARK: - T1 Manifest

    @Test
    func manifestHasTheFieldsAndCounts() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let manager = ProfileManager()
        seed(manager)

        let package = try writeBackup(manager, in: root)
        let manifest = try readManifest(package)

        #expect(manifest.formatVersion == 1)
        #expect(manifest.createdAt == "2026-11-10T10:40:00.000Z")
        #expect(manifest.createdDate == testNow)
        #expect(manifest.appVersion == "1.2")
        #expect(manifest.appBuild == "34")
        #expect(manifest.migrations == GlistenSchema.migrationIdentifiers)
        #expect(manifest.profileCount == 2)
        #expect(manifest.brushingEventCount == 4)
        #expect(manifest.tokenLedgerEntryCount == 4)
        #expect(manifest.databaseFilename == "Glisten.sqlite")
        #expect(manifest.databaseSHA256 == (try BackupPackage.sha256(of: package.appending(path: "Glisten.sqlite"))))
        #expect(manifest.databaseSHA256.count == 64)
    }

    @Test
    func filenameUsesTheDayInTheCalendarTimeZone() {
        #expect(BackupPackage.filename(for: testNow, calendar: testCalendar) == "Glisten-2026-11-10.glistenbackup")
        // testNow is 10:40 UTC, which is already the next day at UTC+14.
        #expect(
            BackupPackage.filename(for: testNow, calendar: .fixed("Pacific/Kiritimati"))
                == "Glisten-2026-11-11.glistenbackup"
        )
    }

    @Test
    func summaryHasTheCountDateAndVersion() throws {
        let root = try TemporaryDirectory()
        defer { root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: root)

        let summary = try DataTransfer.inspectBackup(at: package, workDir: root.url.appending(path: "Work"))
        #expect(summary == BackupSummary(profileCount: 2, createdAt: testNow, appVersion: "1.2"))
    }

    // MARK: - T2 Round trip

    @Test
    func roundTripRestoresEveryColumnOfEveryTable() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let before = try dumpTables(database)
        #expect(before.keys.sorted() == ["brushingEvents", "profileAlbumSelections", "profiles", "tokenLedgerEntries"])
        #expect(before["profiles"]?.rows.count == 2)
        #expect(before["brushingEvents"]?.rows.count == 4)
        #expect(before["tokenLedgerEntries"]?.rows.count == 4)
        #expect(before["profileAlbumSelections"]?.rows.count == 2)

        let package = try writeBackup(manager, in: folders.root)

        // Change the data, so the import must restore it.
        manager.deleteEvent(try #require(manager.events(for: emmaID).first))
        manager.setMilestoneRecord(.none, for: emmaID)
        try database.write { db in
            try ProfileAlbumSelection.find(UUID(-31)).delete().execute(db)
            try ProfileAlbumSelection.find(UUID(-32)).update { $0.localIdentifier = #bind("other") }.execute(db)
        }

        try importBackup(manager, package, folders: folders)

        #expect(try dumpTables(database) == before)
        #expect(try storedProfiles().map(\.name).sorted() == ["Emma", "Noah"])
        #expect(manager.tokenBalance(for: emmaID) == 3)
        #expect(try storedProfiles().first { $0.id == emmaID }?.lastCelebratedMilestone == 7)
    }

    // MARK: - T3 Replace

    @Test
    func importReplacesAndDoesNotMerge() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: Fixed.birthday))
        let package = try writeBackup(manager, in: folders.root)

        manager.addProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))
        manager.addEvent(BrushingEvent(profileID: noahID, timestamp: Fixed.brush1))

        try importBackup(manager, package, folders: folders)

        #expect(try storedProfiles().map(\.name) == ["Emma"])
        #expect(try database.read { try BrushingEvent.fetchCount($0) } == 0)
    }

    // MARK: - T4 Newer schema

    @Test
    func newerSchemaIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try tamper(
            package,
            sql: "INSERT INTO grdb_migrations (identifier) VALUES ('A future migration')",
            manifest: { $0.migrations.append("A future migration") }
        )

        try expectRejected(package, .newerSchema(["A future migration"]), manager: manager, folders: folders)
        #expect(
            BackupPackageError.newerSchema([]).localizedDescription
                == "This backup was made by a newer version of Glisten. Update Glisten, then try again."
        )
    }

    // MARK: - T5 Divergent history

    @Test
    func missingMiddleMigrationIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        let second = GlistenSchema.migrationIdentifiers[1]
        try tamper(
            package,
            sql: "DELETE FROM grdb_migrations WHERE identifier = '\(second)'",
            manifest: { $0.migrations.removeAll { $0 == second } }
        )

        try expectRejected(package, .divergentHistory, manager: manager, folders: folders)
    }

    // MARK: - T6 Damaged packages

    @Test
    func badHashIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try rewriteManifest(package) { $0.databaseSHA256 = String(repeating: "0", count: 64) }

        try expectRejected(package, .checksumMismatch, manager: manager, folders: folders)
    }

    @Test
    func symlinkedDatabaseIsRejectedAndTheTargetIsNotChanged() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let target = try writeBackup(manager, in: folders.root, name: "Target.glistenbackup")
        let package = try writeBackup(manager, in: folders.root)
        let targetDatabase = target.appending(path: BackupPackage.databaseFilename)
        let linkedDatabase = package.appending(path: BackupPackage.databaseFilename)
        try FileManager.default.removeItem(at: linkedDatabase)
        try FileManager.default.createSymbolicLink(at: linkedDatabase, withDestinationURL: targetDatabase)
        let targetBytes = try Data(contentsOf: targetDatabase)

        try expectRejected(package, .damaged("Its database is not a regular file."), manager: manager, folders: folders)
        #expect(try Data(contentsOf: targetDatabase) == targetBytes)
    }

    @Test
    func missingManifestIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try FileManager.default.removeItem(at: package.appending(path: "manifest.json"))

        try expectRejected(package, .notABackup, manager: manager, folders: folders)
    }

    @Test
    func missingDatabaseIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try FileManager.default.removeItem(at: package.appending(path: "Glisten.sqlite"))

        try expectRejected(package, .damaged("It has no database."), manager: manager, folders: folders)
    }

    @Test
    func unknownFormatVersionIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try Data(#"{"formatVersion": 99, "somethingNew": true}"#.utf8)
            .write(to: package.appending(path: "manifest.json"))

        try expectRejected(package, .unsupportedFormatVersion(99), manager: manager, folders: folders)
    }

    @Test
    func garbageDatabaseIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try Data(repeating: 0x5A, count: 4096).write(to: package.appending(path: "Glisten.sqlite"))
        try rewriteManifest(package)

        let before = try dumpTables(database)
        #expect {
            try importBackup(manager, package, folders: folders)
        } throws: { error in
            guard case .damaged = error as? BackupPackageError else { return false }
            return true
        }
        #expect(try dumpTables(database) == before)
    }

    @Test
    func garbageFileIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = folders.root.url.appending(path: "Garbage.glistenbackup")
        try Data("not a package".utf8).write(to: package)

        try expectRejected(package, .notABackup, manager: manager, folders: folders)
    }

    @Test
    func garbageManifestIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try Data([0xFF, 0x00, 0x13]).write(to: package.appending(path: "manifest.json"))

        try expectRejected(package, .notABackup, manager: manager, folders: folders)
    }

    // MARK: - T7 Older file

    @Test
    func olderFileIsMigratedAndImported() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)

        let identifiers = GlistenSchema.migrationIdentifiers
        let older = try DatabaseQueue()
        try GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        ).migrate(older, upTo: identifiers[identifiers.count - 2])
        let oldID = UUID(-3)
        try older.write { db in
            try db.execute(sql: """
                INSERT INTO profiles (id, name, birthday, imageRevealStyle, tintColor)
                VALUES ('\(oldID.uuidString)', 'Old', '2020-01-06 00:00:00.000', 'Fade', 'Blue')
                """)
            try db.execute(sql: """
                INSERT INTO brushingEvents (id, profileID, timestamp)
                VALUES ('\(UUID(-4).uuidString)', '\(oldID.uuidString)', '2026-11-09 08:00:00.000')
                """)
        }
        let package = try BackupPackage.write(
            from: older,
            to: folders.root.url.appending(path: "Older.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
        #expect(try readManifest(package).migrations == Array(identifiers.dropLast()))

        try importBackup(manager, package, folders: folders)

        let profile = try #require(try storedProfiles().first)
        #expect(try storedProfiles().count == 1)
        #expect(profile.id == oldID)
        #expect(profile.name == "Old")
        #expect(profile.lastCelebratedMilestone == 0)
        #expect(profile.celebratedStreakStart == nil)
        #expect(manager.events(for: oldID).count == 1)
    }

    // MARK: - T8 Bad data

    @Test
    func foreignKeyViolationIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try tamper(
            package,
            foreignKeys: false,
            sql: """
                INSERT INTO brushingEvents (id, profileID, timestamp)
                VALUES ('\(UUID(-5).uuidString)', '\(UUID(-6).uuidString)', '2026-11-09 08:00:00.000')
                """,
            manifest: { $0.brushingEventCount += 1 }
        )

        try expectRejected(
            package,
            .damaged("Some of its data is not linked correctly."),
            manager: manager,
            folders: folders
        )
    }

    /// A backup whose ledger entry links to an event that the backup does not have, while
    /// the live database has that event. The restore would delete the live event and the
    /// foreign key would clear the link with no error. `PRAGMA foreign_key_check` on the
    /// staged copy rejects the file first.
    @Test
    func ledgerLinkToAnEventThatOnlyTheLiveDatabaseHasIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try tamper(
            package,
            foreignKeys: false,
            sql: """
                DELETE FROM brushingEvents WHERE id = (
                    SELECT brushingEventID FROM tokenLedgerEntries
                    WHERE brushingEventID IS NOT NULL LIMIT 1
                )
                """,
            manifest: { $0.brushingEventCount -= 1 }
        )

        try expectRejected(
            package,
            .damaged("Some of its data is not linked correctly."),
            manager: manager,
            folders: folders
        )
        let links = manager.ledgerEntries(for: emmaID).compactMap(\.brushingEventID)
        #expect(links.count == 2)
    }

    @Test
    func unknownEnumValueIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try tamper(package, sql: "UPDATE profiles SET imageRevealStyle = 'Sparkle'")

        try expectRejected(
            package,
            .damaged("Some of its data cannot be read by this version of Glisten."),
            manager: manager,
            folders: folders
        )
    }

    /// SQLite keeps two TEXT ids that differ only in letter case, but they decode to one UUID.
    /// The restore would merge the two rows, so the stage rejects the file before any write.
    @Test
    func idsThatDifferOnlyInCaseAreRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try tamper(package, sql: """
            CREATE TEMP TABLE copy AS SELECT * FROM profiles WHERE name = 'Noah';
            UPDATE copy SET id = CASE WHEN id = upper(id) THEN lower(id) ELSE upper(id) END, name = 'Noah 2';
            INSERT INTO profiles SELECT * FROM copy;
            """) { $0.profileCount = 3 }

        try expectRejected(
            package,
            .damaged(ExportImportError.duplicateProfileID(noahID).localizedDescription),
            manager: manager,
            folders: folders
        )
    }

    @Test
    func badLedgerIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try tamper(package, sql: "UPDATE tokenLedgerEntries SET amount = 2000000 WHERE amount = 10")

        try expectRejected(
            package,
            .damaged(ExportImportError.ledgerAmountOutOfRange(2_000_000).localizedDescription),
            manager: manager,
            folders: folders
        )
    }

    @Test
    func countMismatchIsRejected() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try rewriteManifest(package) { $0.profileCount = 3 }

        try expectRejected(package, .countMismatch, manager: manager, folders: folders)
    }

    // MARK: - T9 Source unchanged

    @Test
    func importDoesNotChangeTheSourceAndCleansTheWorkFolder() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        let files = try FileManager.default.contentsOfDirectory(atPath: package.path).sorted()
        #expect(files == ["Glisten.sqlite", "manifest.json"])
        let before = try files.map { try Data(contentsOf: package.appending(path: $0)) }

        _ = try DataTransfer.inspectBackup(at: package, workDir: folders.work)
        try importBackup(manager, package, folders: folders)

        let after = try files.map { try Data(contentsOf: package.appending(path: $0)) }
        #expect(after == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: package.path).sorted() == files)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folders.work.path).isEmpty)
    }

    @Test
    func importBackupGivesTheProfileCountOfThePackage() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: Fixed.birthday))
        let package = try writeBackup(manager, in: folders.root)
        manager.addProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))

        let result = try DataTransfer.importBackup(
            at: package,
            into: database,
            workDir: folders.work,
            safetyBackupDirectory: folders.safety,
            now: testNow,
            appVersion: "1.2",
            appBuild: "34"
        )

        #expect(result.profileCount == 1)
        #expect(try storedProfiles().map(\.id) == [emmaID])
    }

    // MARK: - T10 Safety backups

    @Test
    func importWritesASafetyBackupOfTheCurrentData() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: Fixed.birthday))
        let package = try writeBackup(manager, in: folders.root)
        manager.addProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))
        manager.addEvent(BrushingEvent(profileID: noahID, timestamp: Fixed.brush1))
        let current = try dumpTables(database)

        let safetyBackup = try importBackup(manager, package, folders: folders)

        #expect(safetyBackup.deletingLastPathComponent().lastPathComponent == "Safety")
        #expect(safetyBackup.lastPathComponent == "Glisten-Pre-Import-2026-11-10T10-40-00.000Z.glistenbackup")
        #expect(try storedProfiles().map(\.name) == ["Emma"])

        // Restoring the safety backup gives the data from before the import.
        try importBackup(manager, safetyBackup, folders: folders, now: testNow.addingTimeInterval(1))
        #expect(try dumpTables(database) == current)
    }

    @Test
    func onlyTheNewestFiveSafetyBackupsAreKept() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)
        try FileManager.default.createDirectory(at: folders.safety, withIntermediateDirectories: true)
        let other = folders.safety.appending(path: "My Notes.txt")
        try Data("keep".utf8).write(to: other)

        var written: [URL] = []
        for minute in 0..<7 {
            written.append(try importBackup(
                manager, package, folders: folders, now: testNow.addingTimeInterval(Double(minute) * 60)
            ))
        }

        let names = try FileManager.default.contentsOfDirectory(atPath: folders.safety.path).sorted()
        #expect(names == (written.suffix(5).map(\.lastPathComponent) + ["My Notes.txt"]).sorted())
    }

    @Test
    func aNewSafetyBackupIsKeptWhenTheClockMovedBack() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)

        var later: [URL] = []
        for day in 1...5 {
            later.append(try importBackup(
                manager, package, folders: folders, now: testNow.addingTimeInterval(Double(day) * 86_400)
            ))
        }
        let newest = try importBackup(manager, package, folders: folders, now: testNow)

        let names = try FileManager.default.contentsOfDirectory(atPath: folders.safety.path).sorted()
        #expect(names.count == 5)
        #expect(names.contains(newest.lastPathComponent))
        #expect(names == ([newest] + later.suffix(4)).map(\.lastPathComponent).sorted())
    }

    @Test
    func twoSafetyBackupsInOneMillisecondGetTwoNames() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let package = try writeBackup(manager, in: folders.root)

        let first = try importBackup(manager, package, folders: folders)
        let second = try importBackup(manager, package, folders: folders)

        #expect(first != second)
        #expect(second.lastPathComponent > first.lastPathComponent)
    }

    @Test
    func importStopsWhenTheSafetyBackupFails() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: Fixed.birthday))
        let package = try writeBackup(manager, in: folders.root)
        manager.addProfile(Profile(id: noahID, name: "Noah", birthday: Fixed.birthday))
        manager.addEvent(BrushingEvent(profileID: noahID, timestamp: Fixed.brush1))
        // A file where the folder must be, so the folder cannot be made.
        try Data("blocked".utf8).write(to: folders.safety)
        let before = try dumpTables(database)

        #expect {
            try importBackup(manager, package, folders: folders)
        } throws: { error in
            guard case .safetyBackupFailed = error as? BackupPackageError else { return false }
            return true
        }
        #expect(try dumpTables(database) == before)
    }

    // MARK: - T11 JSON import

    private func legacyJSON(names: [String]) throws -> Data {
        let objects = names.enumerated().map { index, name -> [String: Any] in
            [
                "id": UUID(-(100 + index)).uuidString,
                "name": name,
                "birthday": 0.0,
                "imageRevealStyle": "Bubbles",
                "tintColor": "Blue",
                "brushingEvents": []
            ]
        }
        return try JSONSerialization.data(withJSONObject: objects)
    }

    @Test
    func legacyJSONImportStillWorksAndWritesASafetyBackup() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let current = try dumpTables(database)

        let safetyBackup = try DataTransfer.importExport(
            try legacyJSON(names: ["Ada", "Grace"]),
            into: currentDatabase,
            safetyBackupDirectory: folders.safety,
            now: testNow,
            appVersion: "1.2",
            appBuild: "34"
        ).safetyBackup

        #expect(try storedProfiles().map(\.name).sorted() == ["Ada", "Grace"])
        try importBackup(manager, safetyBackup, folders: folders, now: testNow.addingTimeInterval(1))
        #expect(try dumpTables(database) == current)
    }

    @Test
    func versionTwoJSONImportStillWorksAndWritesASafetyBackup() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        let data = try DataTransfer.exportData(from: currentDatabase)
        let current = try dumpTables(database)
        manager.addProfile(Profile(name: "Extra", birthday: Fixed.birthday))

        let safetyBackup = try DataTransfer.importExport(
            data,
            into: currentDatabase,
            safetyBackupDirectory: folders.safety,
            now: testNow,
            appVersion: "1.2",
            appBuild: "34"
        ).safetyBackup

        #expect(try dumpTables(database) == current)
        let summary = try DataTransfer.inspectBackup(at: safetyBackup, workDir: folders.work)
        #expect(summary.profileCount == 3)
    }

    @Test
    func jsonImportStopsWhenTheSafetyBackupFails() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)
        try Data("blocked".utf8).write(to: folders.safety)
        let before = try dumpTables(database)

        #expect {
            try DataTransfer.importExport(
                try legacyJSON(names: ["Ada"]),
                into: currentDatabase,
                safetyBackupDirectory: folders.safety,
                now: testNow,
                appVersion: "1.2",
                appBuild: "34"
            )
        } throws: { error in
            guard case .safetyBackupFailed = error as? BackupPackageError else { return false }
            return true
        }
        #expect(try dumpTables(database) == before)
    }

    @Test
    func badJSONWritesNoSafetyBackup() throws {
        let folders = Folders(root: try TemporaryDirectory())
        defer { folders.root.remove() }
        let manager = ProfileManager()
        seed(manager)

        #expect(throws: (any Error).self) {
            try DataTransfer.importExport(
                Data("not json".utf8),
                into: currentDatabase,
                safetyBackupDirectory: folders.safety,
                now: testNow,
                appVersion: "1.2",
                appBuild: "34"
            )
        }
        #expect(!FileManager.default.fileExists(atPath: folders.safety.path))
    }
}
