//
//  SyncTests.swift
//  GlistenCoreTests
//
//  iCloud sync: the schema rules, the sync controller, and backups of a synced database.
//  Each test that makes a SyncEngine uses a file database in its own temporary folder, so the
//  metadatabase is a file next to it and no test shares it. The suites run one test at a time.
//

import CloudKit
import Dependencies
import DependenciesTestSupport
import Foundation
import GRDB
import SQLiteData
import Testing
@testable import GlistenCore

/// A migrated file database in a temporary folder.
private struct SyncedDatabase {
    let directory: TemporaryDirectory
    let database: DatabasePool

    init() throws {
        directory = try TemporaryDirectory()
        database = try DatabasePool(path: directory.url.appending(path: "Glisten.sqlite").path)
        try GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        ).migrate(database)
    }

    func remove() {
        try? database.close()
        directory.remove()
    }
}

// MARK: - Schema rules

@MainActor
@Suite(.serialized, .dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct SyncSchemaTests {
    @Dependency(\.defaultDatabase) private var database

    /// The columns of each table when sync was added. Do not change this list. A column that a
    /// later migration adds must be nullable or `NOT NULL ON CONFLICT REPLACE DEFAULT ...`, so
    /// a record from an older app version can still be written.
    private static let frozenBaseline: [String: Set<String>] = [
        "profiles": [
            "id", "name", "birthday", "avatarImageData", "selectedAlbumIdentifier", "imageRevealStyle",
            "tintColor", "morningEnabled", "morningHour", "morningMinute", "eveningEnabled",
            "eveningHour", "eveningMinute", "lastCelebratedMilestone", "celebratedStreakStart",
        ],
        "brushingEvents": ["id", "profileID", "timestamp", "photoLocalIdentifier", "isStreakKeeper"],
        "tokenLedgerEntries": ["id", "profileID", "amount", "reason", "timestamp", "brushingEventID"],
    ]

    /// CloudKit system field names, and the prefix that SQLiteData uses for its own objects.
    private static let reservedNames: Set<String> = [
        "recordname", "recordid", "recordtype", "creationdate", "modificationdate",
        "creatoruserrecordid", "lastmodifieduserrecordid", "recordchangetag", "share", "parent",
    ]

    private struct Column {
        let name: String
        let isNotNull: Bool
        let defaultValue: String?
        let isPrimaryKey: Bool
    }

    private func columns(of table: String) throws -> [Column] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT name, \"notnull\", dflt_value, pk FROM pragma_table_info(?)", arguments: [table])
                .map { Column(name: $0[0], isNotNull: $0[1], defaultValue: $0[2], isPrimaryKey: ($0[3] as Int) > 0) }
        }
    }

    private func userTables() throws -> [String] {
        try database.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_schema
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name != 'grdb_migrations'
                ORDER BY name
                """)
        }
    }

    @Test
    func syncEngineStartsInTheTestContext() throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let controller = SyncController(
            accountChangeBackupDirectory: synced.directory.url.appending(path: "Account"),
            appVersion: "1.0",
            appBuild: "1"
        )

        let engine = controller.start(database: synced.database, startImmediately: false)

        #expect(engine != nil)
        #expect(controller.startError == nil)
        #expect(controller.engine === engine)
    }

    @Test
    func everyTableSyncs() throws {
        #expect(try userTables() == GlistenSync.tableNames.sorted())
    }

    @Test
    func noTableHasAUniqueIndex() throws {
        for table in try userTables() {
            let unique = try database.read { db in
                try String.fetchAll(
                    db,
                    sql: "SELECT name FROM pragma_index_list(?) WHERE \"unique\" = 1 AND origin != 'pk'",
                    arguments: [table]
                )
            }
            #expect(unique.isEmpty, "\(table) has a unique index: \(unique)")
        }
    }

    /// A foreign key column is exempt: each record always carries its parent, and the
    /// columns `profileID` shipped as NOT NULL with no default before sync.
    @Test
    func everyNotNullColumnHasADefault() throws {
        for table in try userTables() {
            let foreignKeys = Set(try database.read { db in
                try String.fetchAll(db, sql: "SELECT \"from\" FROM pragma_foreign_key_list(?)", arguments: [table])
            })
            for column in try columns(of: table)
            where column.isNotNull && !column.isPrimaryKey && !foreignKeys.contains(column.name) {
                #expect(column.defaultValue != nil, "\(table).\(column.name) is NOT NULL with no default")
            }
        }
    }

    @Test
    func columnsAfterTheBaselineAreNullableOrReplaceOnConflict() throws {
        for table in try userTables() {
            let baseline = try #require(Self.frozenBaseline[table], "\(table) is not in the frozen baseline")
            let sql = try database.read { db in
                try String.fetchOne(db, sql: "SELECT sql FROM sqlite_schema WHERE name = ?", arguments: [table]) ?? ""
            }
            for column in try columns(of: table) where !baseline.contains(column.name) {
                guard column.isNotNull else { continue }
                let pattern = "\"\(column.name)\"[^,]*NOT NULL ON CONFLICT REPLACE"
                #expect(
                    sql.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil,
                    "\(table).\(column.name) is NOT NULL without ON CONFLICT REPLACE"
                )
            }
            // A column is never removed or renamed.
            let names = Set(try columns(of: table).map(\.name))
            #expect(baseline.subtracting(names).isEmpty, "\(table) lost columns: \(baseline.subtracting(names))")
        }
    }

    @Test
    func noNameIsReserved() throws {
        for table in try userTables() {
            #expect(!table.lowercased().hasPrefix("sqlitedata"))
            for column in try columns(of: table) {
                #expect(!Self.reservedNames.contains(column.name.lowercased()), "\(table).\(column.name) is reserved")
                #expect(!column.name.lowercased().hasPrefix("sqlitedata"))
            }
        }
    }
}

// MARK: - Sync controller

@MainActor
@Suite(.serialized, .dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
})
struct SyncControllerTests {
    private let profileID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!

    private func makeController(in synced: SyncedDatabase) -> (SyncController, SyncEngine) {
        let controller = SyncController(
            accountChangeBackupDirectory: synced.directory.url.appending(path: "Account Change Backups"),
            appVersion: "1.0",
            appBuild: "1"
        )
        let engine = controller.start(database: synced.database, startImmediately: false)!
        return (controller, engine)
    }

    private func addProfile(to synced: SyncedDatabase) throws {
        try synced.database.write { db in
            try Profile.insert { Profile(id: profileID, name: "Emma", birthday: testBirthday) }.execute(db)
            try BrushingEvent.insert { BrushingEvent(profileID: profileID, timestamp: testNow) }.execute(db)
        }
    }

    private func counts(_ synced: SyncedDatabase) throws -> (profiles: Int, events: Int) {
        try synced.database.read { db in
            (try Profile.fetchCount(db), try BrushingEvent.fetchCount(db))
        }
    }

    @Test
    func switchAccountsWritesABackupAndKeepsTheRows() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        // Write before the engine exists. A write to a stopped engine queues a task that
        // could outlive the test folder.
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)

        await controller.syncEngine(
            engine,
            accountChanged: .switchAccounts(
                previousUser: CKRecord.ID(recordName: "old"),
                currentUser: CKRecord.ID(recordName: "new")
            )
        )

        #expect(try counts(synced) == (1, 1))
        let change = try #require(controller.lastAccountChange)
        #expect(change.kind == .switchAccounts)
        #expect(change.date == testNow)
        let backup = try #require(change.backupURL)
        #expect(backup.deletingLastPathComponent().lastPathComponent == "Account Change Backups")
        #expect(backup.lastPathComponent.hasPrefix(BackupPackage.accountChangeBackupPrefix))
        let manifest = try BackupPackage.readManifest(in: backup)
        #expect(manifest.profileCount == 1)
        #expect(manifest.brushingEventCount == 1)
    }

    @Test
    func signOutWritesABackupAndKeepsTheRows() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        // Write before the engine exists. A write to a stopped engine queues a task that
        // could outlive the test folder.
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)

        await controller.syncEngine(engine, accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old")))

        #expect(try counts(synced) == (1, 1))
        #expect(controller.lastAccountChange?.kind == .signOut)
        #expect(controller.lastAccountChange?.backupURL != nil)
    }

    @Test
    func accountChangeBackupsAreNeverPruned() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        // Write before the engine exists. A write to a stopped engine queues a task that
        // could outlive the test folder.
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)

        for _ in 0..<(BackupPackage.safetyBackupLimit + 2) {
            await controller.syncEngine(engine, accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old")))
        }

        let names = try BackupPackage.backupNames(
            in: controller.accountChangeBackupDirectory,
            prefix: BackupPackage.accountChangeBackupPrefix
        )
        #expect(names.count == BackupPackage.safetyBackupLimit + 2)
    }

    @Test
    func signInWritesNoBackup() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (controller, engine) = makeController(in: synced)

        await controller.syncEngine(engine, accountChanged: .signIn(currentUser: CKRecord.ID(recordName: "new")))

        #expect(controller.lastAccountChange?.kind == .signIn)
        #expect(controller.lastAccountChange?.backupURL == nil)
        #expect(!FileManager.default.fileExists(atPath: controller.accountChangeBackupDirectory.path))
    }

    @Test
    func aSecondStartMakesNoSecondEngine() throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (controller, engine) = makeController(in: synced)

        #expect(controller.start(database: synced.database, startImmediately: false) == nil)
        #expect(controller.engine === engine)
    }

    @Test
    func syncNowThrowsWhenSyncDidNotStart() async {
        let controller = SyncController(
            accountChangeBackupDirectory: URL(filePath: "/nonexistent"),
            appVersion: "1.0",
            appBuild: "1"
        )
        await #expect(throws: SyncControllerError.notRunning(nil)) {
            try await controller.syncNow()
        }
    }
}

// MARK: - Backups of a synced database

@MainActor
@Suite(.serialized, .dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
})
struct BackupWithSyncTests {
    @Test
    func packageHoldsOnlyAppData() throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let controller = SyncController(
            accountChangeBackupDirectory: synced.directory.url.appending(path: "Account"),
            appVersion: "1.0",
            appBuild: "1"
        )
        // Write before the engine exists. A write to a stopped engine queues a task that
        // could outlive the test folder.
        let profileID = UUID()
        try synced.database.write { db in
            try Profile.insert { Profile(id: profileID, name: "Emma", birthday: testBirthday) }.execute(db)
        }
        _ = try #require(controller.start(database: synced.database, startImmediately: false))
        // The engine attached the metadatabase and made its triggers on the live connection.
        let liveFacts = try synced.database.write { db in
            (
                databases: try String.fetchAll(db, sql: "SELECT name FROM pragma_database_list"),
                tempTriggers: try Int.fetchOne(db, sql: "SELECT count(*) FROM temp.sqlite_master WHERE type = 'trigger'") ?? 0
            )
        }
        #expect(liveFacts.databases.contains("sqlitedata_icloud"))
        #expect(liveFacts.tempTriggers > 0)

        let package = synced.directory.url.appending(path: "Backup.glistenbackup")
        try BackupPackage.write(from: synced.database, to: package, now: testNow, appVersion: "1.0", appBuild: "1")

        let copy = try DatabaseQueue(path: package.appending(path: BackupPackage.databaseFilename).path)
        defer { try? copy.close() }
        let objects = try copy.read { db in
            try String.fetchAll(db, sql: "SELECT type || ' ' || name FROM sqlite_master WHERE name LIKE 'sqlitedata%' OR type = 'trigger'")
        }
        #expect(objects.isEmpty)
        let profiles = try copy.read { db in try Profile.fetchAll(db) }
        #expect(profiles.map(\.id) == [profileID])

        let staged = try BackupPackage.stage(package, in: synced.directory.url.appending(path: "Work"))
        #expect(staged.profiles.map(\.id) == [profileID])
    }
}
