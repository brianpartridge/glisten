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
import Synchronization
import Testing
@testable import GlistenCore

/// A migrated file database in a temporary folder.
private struct SyncedDatabase {
    let directory: TemporaryDirectory
    let database: DatabasePool

    /// Migrates the database up to `lastMigration`, or with all migrations when it is nil.
    init(upTo lastMigration: String? = nil) throws {
        directory = try TemporaryDirectory()
        database = try DatabasePool(path: directory.url.appending(path: "Glisten.sqlite").path)
        let migrator = GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        )
        if let lastMigration {
            try migrator.migrate(database, upTo: lastMigration)
        } else {
            try migrator.migrate(database)
        }
    }

    /// Runs the migrations that are not applied yet.
    func migrateAll() throws {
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
    $0.uuid = .incrementing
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
            "eveningHour", "eveningMinute", "lastCelebratedMilestone", "celebratedStreakStart"
        ],
        "brushingEvents": ["id", "profileID", "timestamp", "photoLocalIdentifier", "isStreakKeeper"],
        "tokenLedgerEntries": ["id", "profileID", "amount", "reason", "timestamp", "brushingEventID"]
    ]

    /// The columns of each table that a migration created after sync was added, as created. Do
    /// not change an entry. A column that a later migration adds to one of these tables obeys
    /// the same rule as a column after `frozenBaseline`.
    private static let tablesAddedAfterTheBaseline: [String: Set<String>] = [
        "profileAlbumSelections": [
            "id", "profileID", "localIdentifier", "cloudIdentifier", "smartAlbumSubtype", "createdAt"
        ]
    ]

    /// CloudKit system field names, and the prefix that SQLiteData uses for its own objects.
    private static let reservedNames: Set<String> = [
        "recordname", "recordid", "recordtype", "creationdate", "modificationdate",
        "creatoruserrecordid", "lastmodifieduserrecordid", "recordchangetag", "share", "parent"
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

    /// Each table has the `id` primary key that SQLiteData documents, so an insert of a draft
    /// with no id gets a new id from the database. A new table must use the same column.
    @Test
    func everyTableHasAnIDWithTheUUIDDefault() throws {
        for table in try userTables() {
            let primaryKeys = try columns(of: table).filter(\.isPrimaryKey)
            #expect(primaryKeys.map(\.name) == ["id"], "\(table) must have the primary key \"id\"")
            let id = try #require(primaryKeys.first, "\(table) has no primary key")
            #expect(id.isNotNull, "\(table).id must be NOT NULL")
            #expect(id.defaultValue == "uuid()", "\(table).id must have DEFAULT (uuid())")
            let tableSQL = try database.read { db in
                try #sql(
                    #"SELECT "sql" FROM sqlite_schema WHERE "type" = 'table' AND "name" = \#(bind: table)"#,
                    as: String.self
                )
                .fetchOne(db)
            }
            #expect(
                tableSQL?.contains(#""id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid())"#) == true,
                "\(table).id must be NOT NULL ON CONFLICT REPLACE, so a draft with a NULL id gets the default"
            )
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
            let baseline = try #require(
                Self.frozenBaseline[table] ?? Self.tablesAddedAfterTheBaseline[table],
                "\(table) is not in the frozen baseline or in the added tables"
            )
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
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
})
struct SyncControllerTests {
    private let profileID = UUID(-1)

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
            try BrushingEvent.insert { BrushingEvent(id: UUID(-1001), profileID: profileID, timestamp: testNow) }.execute(db)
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

    /// The delegate itself changes nothing on a switch: it writes no app row and no sync
    /// metadata. Only the parent's choice removes the local data. If the parent keeps the
    /// data, this is the known limit (see AGENTS.md, "Account changes").
    @Test
    func switchAccountsChangesNoRowAndNoMetadataBeforeTheParentChooses() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)
        try await synced.database.write { db in
            try db.execute(sql: "CREATE TEMP TABLE writeLog (tableName TEXT, kind TEXT)")
            for table in GlistenSync.tableNames {
                for kind in ["INSERT", "UPDATE", "DELETE"] {
                    try db.execute(sql: """
                        CREATE TEMP TRIGGER "log_\(table)_\(kind)" AFTER \(kind) ON "\(table)"
                        BEGIN INSERT INTO writeLog VALUES ('\(table)', '\(kind)'); END
                        """)
                }
            }
        }
        let metadataBefore = try await synced.database.write { db in try SyncMetadata.fetchAll(db) }

        await controller.syncEngine(
            engine,
            accountChanged: .switchAccounts(
                previousUser: CKRecord.ID(recordName: "old"),
                currentUser: CKRecord.ID(recordName: "new")
            )
        )

        let log = try await synced.database.write { db in try Int.fetchOne(db, sql: "SELECT count(*) FROM writeLog") }
        #expect(log == 0)
        let metadataAfter = try await synced.database.write { db in try SyncMetadata.fetchAll(db) }
        #expect(metadataAfter == metadataBefore)
        #expect(try await synced.database.read { db in try Profile.fetchCount(db) } == 1)
        #expect(controller.lastAccountChange?.backupURL != nil)
    }

    private func switchAccounts(_ controller: SyncController, _ engine: SyncEngine) async {
        await controller.syncEngine(
            engine,
            accountChanged: .switchAccounts(
                previousUser: CKRecord.ID(recordName: "old"),
                currentUser: CKRecord.ID(recordName: "new")
            )
        )
    }

    private func metadata(_ synced: SyncedDatabase) async throws -> [SyncMetadata] {
        try await synced.database.write { db in try SyncMetadata.fetchAll(db) }
    }

    @Test
    func switchAccountsAsksTheParent() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)

        await switchAccounts(controller, engine)

        let prompt = try #require(controller.accountChangePrompt)
        #expect(controller.isAccountChangeAlertPresented)
        #expect(!controller.isAccountChangeParentalGatePresented)
        #expect(prompt.kind == .switchAccounts)
        #expect(prompt.canRemoveLocalData)
        #expect(prompt.title == "iCloud Account Changed")
        #expect(prompt.removeButtonTitle == "Use New Account")
        #expect(prompt.keepButtonTitle == "Keep on This iPhone")
        let backup = try #require(prompt.backupURL)
        #expect(prompt.message.contains(backup.lastPathComponent))
        #expect(prompt.message.contains("restore the backup"))
        #expect(prompt.message.contains("does not upload to a new account until it changes"))
        #expect(controller.lastAccountChange?.resolution == nil)
    }

    @Test
    func signOutAsksTheParentWithItsOwnWords() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)

        await controller.syncEngine(engine, accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old")))

        let prompt = try #require(controller.accountChangePrompt)
        #expect(prompt.title == "Signed Out of iCloud")
        #expect(prompt.removeButtonTitle == "Remove from This iPhone")
        #expect(prompt.message.contains("Your data in iCloud does not change"))
    }

    @Test
    func signInAsksNothing() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (controller, engine) = makeController(in: synced)

        await controller.syncEngine(engine, accountChanged: .signIn(currentUser: CKRecord.ID(recordName: "new")))

        #expect(controller.accountChangePrompt == nil)
        #expect(!controller.isAccountChangeAlertPresented)
    }

    @Test
    func aFailedBackupOffersOnlyToKeepTheData() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        // A file where the backup folder must be, so the backup cannot be written.
        let blocked = synced.directory.url.appending(path: "Blocked")
        try Data().write(to: blocked)
        let recorder = LogRecorder()
        let controller = withDependencies {
            $0.glistenLog = recorder.log
        } operation: {
            SyncController(accountChangeBackupDirectory: blocked, appVersion: "1.0", appBuild: "1")
        }
        let engine = try #require(controller.start(database: synced.database, startImmediately: false))

        await switchAccounts(controller, engine)

        #expect(recorder.entries.map(\.message) == ["The account change backup failed. The local data is not changed."])
        #expect(recorder.entries.map(\.category) == [.backup])

        let prompt = try #require(controller.accountChangePrompt)
        #expect(!prompt.canRemoveLocalData)
        #expect(prompt.backupURL == nil)
        #expect(prompt.message.contains("could not save a backup"))
        #expect(prompt.message.contains(try #require(prompt.backupError)))

        controller.removeLocalDataButtonTapped()

        #expect(!controller.isAccountChangeParentalGatePresented)
        #expect(controller.accountChangePrompt != nil)
        #expect(try counts(synced) == (1, 1))
    }

    @Test
    func keepOnThisIPhoneKeepsTheRows() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)
        await switchAccounts(controller, engine)

        controller.keepLocalDataButtonTapped()

        #expect(controller.accountChangePrompt == nil)
        #expect(!controller.isAccountChangeAlertPresented)
        #expect(controller.lastAccountChange?.resolution == .keptLocalData)
        #expect(try counts(synced) == (1, 1))
    }

    @Test
    func aCancelledParentalGateAsksAgain() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)
        await switchAccounts(controller, engine)

        controller.removeLocalDataButtonTapped()

        #expect(controller.isAccountChangeParentalGatePresented)
        #expect(!controller.isAccountChangeAlertPresented)

        await controller.accountChangeParentalGateDismissed()

        #expect(!controller.isAccountChangeParentalGatePresented)
        #expect(controller.isAccountChangeAlertPresented)
        #expect(controller.accountChangePrompt != nil)
        #expect(controller.lastAccountChange?.resolution == nil)
        #expect(try counts(synced) == (1, 1))
    }

    /// The full "Back up, then ask" path: the rows synced to the old account, the parent
    /// chooses "Use New Account", and then restores the account change backup. The restore
    /// inserts each row as new, so each row uploads to the new account.
    @Test
    func useNewAccountThenRestoreUploadsEachRow() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)
        try await engine.start()
        defer { engine.stop() }
        try await engine.syncChanges()
        let synchronized = try await metadata(synced)
        #expect(synchronized.count == 2)
        #expect(synchronized.allSatisfy { $0.hasLastKnownServerRecord })

        await switchAccounts(controller, engine)
        let backup = try #require(controller.accountChangePrompt?.backupURL)
        controller.removeLocalDataButtonTapped()
        controller.accountChangeParentalGatePassed()
        await controller.accountChangeParentalGateDismissed()

        #expect(controller.accountChangePrompt == nil)
        #expect(!controller.isAccountChangeAlertPresented)
        #expect(controller.lastAccountChange?.resolution == .removedLocalData)
        #expect(try counts(synced) == (0, 0))
        #expect(try await metadata(synced).isEmpty)

        let staged = try BackupPackage.stage(backup, in: synced.directory.url.appending(path: "Work"))
        try await synced.database.write { db in try BackupPackage.replaceAll(with: staged, in: db) }

        #expect(try counts(synced) == (1, 1))
        let restored = try await metadata(synced)
        #expect(restored.count == 2)
        #expect(restored.allSatisfy { !$0.hasLastKnownServerRecord })

        try await engine.syncChanges()

        let uploaded = try await metadata(synced)
        #expect(uploaded.count == 2)
        #expect(uploaded.allSatisfy { $0.hasLastKnownServerRecord })
    }

    /// A sign in arrives while the sign out prompt is open. The old prompt and its gate close,
    /// so a pass of the gate cannot remove data under the old "Signed Out" words.
    @Test
    func aSignInBeforeTheParentAnswersClosesTheSignOutPrompt() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)
        await controller.syncEngine(engine, accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old")))
        controller.removeLocalDataButtonTapped()
        controller.accountChangeParentalGatePassed()
        #expect(controller.isAccountChangeParentalGatePresented)

        await controller.syncEngine(engine, accountChanged: .signIn(currentUser: CKRecord.ID(recordName: "new")))

        #expect(controller.accountChangePrompt == nil)
        #expect(!controller.isAccountChangeAlertPresented)
        #expect(!controller.isAccountChangeParentalGatePresented)
        #expect(controller.lastAccountChange?.kind == .signIn)

        await controller.accountChangeParentalGateDismissed()

        #expect(controller.lastAccountChange?.resolution == nil)
        #expect(!controller.isAccountChangeAlertPresented)
        #expect(try counts(synced) == (1, 1))
    }

    /// A switch arrives while the sign out gate is open. The gate closes, and the alert shows
    /// the words of the switch. The old pass of the gate does not count.
    @Test
    func aNewChangeReplacesTheOpenPromptAndResetsTheGate() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)
        await controller.syncEngine(engine, accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old")))
        controller.removeLocalDataButtonTapped()
        controller.accountChangeParentalGatePassed()

        await switchAccounts(controller, engine)

        #expect(controller.accountChangePrompt?.kind == .switchAccounts)
        #expect(controller.isAccountChangeAlertPresented)
        #expect(!controller.isAccountChangeParentalGatePresented)

        await controller.accountChangeParentalGateDismissed()

        #expect(controller.accountChangePrompt?.kind == .switchAccounts)
        #expect(controller.lastAccountChange?.resolution == nil)
        #expect(try counts(synced) == (1, 1))
    }

    /// A brush saved while the prompt is open is not in the account change backup. A new
    /// backup just before the removal holds it.
    @Test
    func removalWritesANewBackupWithChangesFromWhileThePromptWasOpen() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)
        try await engine.start()
        defer { engine.stop() }
        await switchAccounts(controller, engine)
        let promptBackup = try #require(controller.accountChangePrompt?.backupURL)

        try await synced.database.write { db in
            try BrushingEvent.insert { BrushingEvent(id: UUID(-1002), profileID: profileID, timestamp: testNow) }.execute(db)
        }
        controller.removeLocalDataButtonTapped()
        controller.accountChangeParentalGatePassed()
        await controller.accountChangeParentalGateDismissed()

        #expect(controller.lastAccountChange?.resolution == .removedLocalData)
        #expect(try counts(synced) == (0, 0))
        let removalBackup = try #require(controller.lastAccountChange?.removalBackupURL)
        #expect(removalBackup != promptBackup)
        #expect(removalBackup.lastPathComponent.hasPrefix(BackupPackage.accountChangeBackupPrefix))
        #expect(try BackupPackage.readManifest(in: promptBackup).brushingEventCount == 1)
        let manifest = try BackupPackage.readManifest(in: removalBackup)
        #expect(manifest.profileCount == 1)
        #expect(manifest.brushingEventCount == 2)
    }

    @Test
    func aFailedRemovalBackupRemovesNothing() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let recorder = LogRecorder()
        let (controller, engine) = withDependencies {
            $0.glistenLog = recorder.log
        } operation: {
            makeController(in: synced)
        }
        await switchAccounts(controller, engine)
        #expect(controller.accountChangePrompt?.canRemoveLocalData == true)
        // A file where the backup folder must be, so the new backup cannot be written.
        try FileManager.default.removeItem(at: controller.accountChangeBackupDirectory)
        try Data().write(to: controller.accountChangeBackupDirectory)

        controller.removeLocalDataButtonTapped()
        controller.accountChangeParentalGatePassed()
        await controller.accountChangeParentalGateDismissed()

        #expect(recorder.entries.map(\.message) == ["The backup before the removal failed. The local data is not removed."])

        guard case .removeFailed = controller.lastAccountChange?.resolution else {
            Issue.record("Expected removeFailed, got \(String(describing: controller.lastAccountChange?.resolution))")
            return
        }
        #expect(controller.lastAccountChange?.removalBackupURL == nil)
        #expect(try counts(synced) == (1, 1))
    }

    @Test
    func theDelegateForwardsToTheController() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        let (controller, engine) = makeController(in: synced)
        let delegate = SyncControllerDelegate(controller: controller)

        await delegate.syncEngine(engine, accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old")))

        #expect(controller.accountChangePrompt?.kind == .signOut)
    }

    /// The engine holds its delegate strongly. The delegate holds the controller weakly, so
    /// the engine does not keep the controller alive.
    @Test
    func theControllerDeinitializesWhileItsEngineIsAlive() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try addProfile(to: synced)
        weak var weakController: SyncController?
        var engine: SyncEngine?
        var delegate: SyncControllerDelegate?
        do {
            let controller = SyncController(
                accountChangeBackupDirectory: synced.directory.url.appending(path: "Account Change Backups"),
                appVersion: "1.0",
                appBuild: "1"
            )
            engine = controller.start(database: synced.database, startImmediately: false)
            delegate = SyncControllerDelegate(controller: controller)
            weakController = controller
        }
        #expect(engine != nil)

        // The status task holds the controller weakly, so the controller ends with the scope.
        #expect(weakController == nil)
        #expect(delegate?.controller == nil)
        // With no controller, an account change does nothing and removes no row.
        await delegate?.syncEngine(try #require(engine), accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old")))
        #expect(try counts(synced) == (1, 1))
    }

    @Test
    func signOutWritesABackupAndKeepsTheRows() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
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

    /// A stopped engine returns from `syncChanges()` with no fetch. So `syncNow()` must throw,
    /// and a caller does not report a sync that did not happen.
    @Test
    func syncNowThrowsWhenTheEngineIsStopped() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (controller, engine) = makeController(in: synced)
        #expect(!engine.isRunning)
        #expect(!controller.isRunning)

        await #expect(throws: SyncControllerError.notRunning(SyncControllerError.stoppedReason)) {
            try await controller.syncNow()
        }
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

// MARK: - Sync pause during restores

/// Records the running state of the engine each time a restore inserts a profile.
private final class RunningProbe: Sendable {
    private let values = Mutex<[Bool]>([])

    var recorded: [Bool] { values.withLock { $0 } }

    /// Adds a temporary trigger on the writer connection. It fires inside the restore
    /// transaction, so it shows the engine state during the restore.
    func install(on database: DatabasePool, engine: SyncEngine) throws {
        let function = DatabaseFunction("glistenTestProbe", argumentCount: 0, pure: false) { [self] _ in
            let isRunning = engine.isRunning
            values.withLock { $0.append(isRunning) }
            return nil
        }
        try database.write { db in
            db.add(function: function)
            try db.execute(sql: """
                CREATE TEMP TRIGGER glistenTestProbe AFTER INSERT ON profiles
                BEGIN SELECT glistenTestProbe(); END
                """)
        }
    }
}

/// Records the running state of the engine each time the writer connection starts a
/// `VACUUM INTO`, the statement of a backup of a database writer.
private final class BackupProbe: Sendable {
    private let values = Mutex<[Bool]>([])

    var recorded: [Bool] { values.withLock { $0 } }

    func install(on database: DatabasePool, engine: SyncEngine) throws {
        try database.writeWithoutTransaction { db in
            db.trace { [self] event in
                guard case .statement(let statement) = event, statement.sql.contains("VACUUM INTO") else { return }
                let isRunning = engine.isRunning
                values.withLock { $0.append(isRunning) }
            }
        }
    }
}

@MainActor
@Suite(.serialized, .dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
})
struct SyncPauseTests {
    private struct Failure: Error {}

    private func makeController(in synced: SyncedDatabase) throws -> (SyncController, SyncEngine) {
        let controller = SyncController(
            accountChangeBackupDirectory: synced.directory.url.appending(path: "Account Change Backups"),
            appVersion: "1.0",
            appBuild: "1"
        )
        let engine = try #require(controller.start(database: synced.database, startImmediately: false))
        return (controller, engine)
    }

    private func metadata(_ synced: SyncedDatabase) async throws -> [SyncMetadata] {
        try await synced.database.write { db in try SyncMetadata.fetchAll(db) }
    }

    @Test
    func theEngineIsStoppedDuringTheWorkAndStartsAfter() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (controller, engine) = try makeController(in: synced)
        try await engine.start()
        defer { engine.stop() }

        let runningDuringWork = await controller.withSyncPaused { engine.isRunning }

        #expect(!runningDuringWork)
        #expect(engine.isRunning)
    }

    @Test
    func theEngineStartsAfterAThrownError() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (controller, engine) = try makeController(in: synced)
        try await engine.start()
        defer { engine.stop() }
        var runningDuringWork: Bool?

        await #expect(throws: Failure.self) {
            try await controller.withSyncPaused { () throws(Failure) in
                runningDuringWork = engine.isRunning
                throw Failure()
            }
        }

        #expect(runningDuringWork == false)
        #expect(engine.isRunning)
    }

    @Test
    func aStoppedEngineStaysStopped() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (controller, engine) = try makeController(in: synced)
        #expect(!engine.isRunning)

        let ran = await controller.withSyncPaused { true }

        #expect(ran)
        #expect(!engine.isRunning)
    }

    @Test
    func noEngineRunsTheWorkWithNoPause() async {
        let controller = SyncController(
            accountChangeBackupDirectory: URL(filePath: "/nonexistent"),
            appVersion: "1.0",
            appBuild: "1"
        )

        let value = await controller.withSyncPaused { 42 }

        #expect(value == 42)
        #expect(!controller.isRunning)
    }

    /// SQLiteData 1.13.0 writes the pending change of a local write in the same transaction
    /// as the row, also while the engine is stopped. So a start right after the write sends
    /// the row, with no wait for a queued task.
    @Test
    func aWriteWhileTheEngineIsStoppedUploadsAfterTheStart() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (_, engine) = try makeController(in: synced)
        try await engine.start()
        defer { engine.stop() }
        engine.stop()
        let profileID = UUID(-11)

        try await synced.database.write { db in
            try Profile.insert { Profile(id: profileID, name: "Emma", birthday: testBirthday) }.execute(db)
        }
        try await engine.start()
        try await engine.syncChanges()

        let uploaded = try await metadata(synced)
        #expect(uploaded.map(\.recordPrimaryKey) == [profileID.uuidString.lowercased()])
        #expect(uploaded.allSatisfy { $0.hasLastKnownServerRecord })
    }

    /// A package restore and a JSON import do not stop the engine. The safety backup and the
    /// restore are one write transaction, so the restore changes go through the live path of
    /// the running engine, and the next sync uploads each restored row.
    @Test(arguments: [false, true])
    func aRestoreWithARunningEngineUploadsEachRow(json: Bool) async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let source = try SyncedDatabase()
        defer { source.remove() }
        let profileID = UUID(-21)
        let eventID = UUID(-22)
        let entryID = UUID(-23)
        let data: Data
        let package: URL
        do {
            insertProfile(Profile(id: profileID, name: "Restored", birthday: testBirthday), into: source.database)
            insertEvent(BrushingEvent(id: eventID, profileID: profileID, timestamp: testNow), into: source.database)
            insertLedgerEntries([
                TokenLedgerEntry(
                    id: entryID,
                    profileID: profileID,
                    amount: 5,
                    reason: .brushSession,
                    timestamp: testNow,
                    brushingEventID: eventID
                )
            ], into: source.database)
            data = try DataTransfer.exportData(from: source.database)
            package = try DataTransfer.writeBackup(
                of: source.database,
                to: source.directory.url.appending(path: "Picked.glistenbackup"),
                now: testNow,
                appVersion: "1.0",
                appBuild: "1"
            )
        }
        let (controller, engine) = try makeController(in: synced)
        let probe = RunningProbe()
        try probe.install(on: synced.database, engine: engine)
        try await engine.start()
        defer { engine.stop() }
        #expect(controller.isRunning)
        let safety = synced.directory.url.appending(path: "Pre-Import Backups")
        let vm = withDependencies {
            $0.defaultDatabase = synced.database
        } operation: {
            ProfileTransferViewModel(
                dismiss: {},
                notificationScheduler: FakeNotificationScheduler(),
                appVersion: "1.0",
                appBuild: "1",
                workDirectory: synced.directory.url.appending(path: "Work"),
                safetyBackupDirectory: safety,
                copyPickedItem: { try FileManager.default.copyItem(at: $0, to: $1) },
                readFile: { _ in data }
            )
        }
        vm.fileImported(result: .success(json ? URL(filePath: "/nonexistent/Glisten.json") : package))

        await vm.importConfirmed()

        #expect(vm.state.isError == false)
        let restoredIDs = try await synced.database.read { db in try Profile.inListOrder.fetchAll(db) }.map(\.id)
        #expect(restoredIDs == [profileID])
        #expect(probe.recorded == [true])
        #expect(engine.isRunning)
        #expect(try BackupPackage.backupNames(in: safety, prefix: BackupPackage.safetyBackupPrefix).count == 1)

        try await engine.syncChanges()
        let uploaded = try await metadata(synced)
        #expect(
            Set(uploaded.map(\.recordPrimaryKey))
                == Set([profileID, eventID, entryID].map { $0.uuidString.lowercased() })
        )
        #expect(uploaded.count == 3)
        #expect(uploaded.allSatisfy { $0.hasLastKnownServerRecord })
    }

    /// The removal backup and `deleteLocalData()` run with the engine stopped.
    /// `deleteLocalData()` starts the engine at its end.
    @Test
    func theRemovalRunsWithTheEngineStoppedAndStartsAfter() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try await synced.database.write { db in
            try Profile.insert { Profile(id: UUID(-1003), name: "Emma", birthday: testBirthday) }.execute(db)
        }
        let (controller, engine) = try makeController(in: synced)
        try await engine.start()
        defer { engine.stop() }
        await controller.syncEngine(
            engine,
            accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old"))
        )

        let backupProbe = BackupProbe()
        try backupProbe.install(on: synced.database, engine: engine)

        controller.removeLocalDataButtonTapped()
        controller.accountChangeParentalGatePassed()
        await controller.accountChangeParentalGateDismissed()

        #expect(controller.lastAccountChange?.resolution == .removedLocalData)
        #expect(controller.lastAccountChange?.removalBackupURL != nil)
        #expect(backupProbe.recorded == [false])
        #expect(try await synced.database.read { db in try Profile.fetchCount(db) } == 0)
        #expect(engine.isRunning)
    }

    /// A failed removal backup removes nothing, and the engine starts again.
    @Test
    func aFailedRemovalBackupStartsTheEngineAgain() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try await synced.database.write { db in
            try Profile.insert { Profile(id: UUID(-1004), name: "Emma", birthday: testBirthday) }.execute(db)
        }
        let recorder = LogRecorder()
        let (controller, engine) = try withDependencies {
            $0.glistenLog = recorder.log
        } operation: {
            try makeController(in: synced)
        }
        try await engine.start()
        defer { engine.stop() }
        await controller.syncEngine(
            engine,
            accountChanged: .signOut(previousUser: CKRecord.ID(recordName: "old"))
        )
        try FileManager.default.removeItem(at: controller.accountChangeBackupDirectory)
        try Data().write(to: controller.accountChangeBackupDirectory)

        controller.removeLocalDataButtonTapped()
        controller.accountChangeParentalGatePassed()
        await controller.accountChangeParentalGateDismissed()

        #expect(recorder.entries.map(\.message) == ["The backup before the removal failed. The local data is not removed."])

        guard case .removeFailed = controller.lastAccountChange?.resolution else {
            Issue.record("Expected removeFailed, got \(String(describing: controller.lastAccountChange?.resolution))")
            return
        }
        #expect(try await synced.database.read { db in try Profile.fetchCount(db) } == 1)
        #expect(engine.isRunning)
    }
}

// MARK: - Safety backups inside the restore transaction

@MainActor
@Suite(.serialized, .dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
})
struct RestoreSafetyBackupTests {
    private let liveID = UUID(-31)
    private let syncedID = UUID(-32)
    private let restoredID = UUID(-33)

    /// A JSON export and a backup package that hold only the restored profile.
    private func restoreSource() throws -> (source: SyncedDatabase, data: Data, package: URL) {
        let source = try SyncedDatabase()
        insertProfile(Profile(id: restoredID, name: "Restored", birthday: testBirthday), into: source.database)
        let package = try DataTransfer.writeBackup(
            of: source.database,
            to: source.directory.url.appending(path: "Picked.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
        return (source, try DataTransfer.exportData(from: source.database), package)
    }

    private func importFile(
        json: Bool,
        data: Data,
        package: URL,
        in synced: SyncedDatabase
    ) throws -> URL {
        let safety = synced.directory.url.appending(path: "Pre-Import Backups")
        if json {
            return try DataTransfer.importExport(
                data,
                into: synced.database,
                safetyBackupDirectory: safety,
                now: testNow,
                appVersion: "1.0",
                appBuild: "1"
            ).safetyBackup
        }
        return try DataTransfer.importBackup(
            at: package,
            into: synced.database,
            workDir: synced.directory.url.appending(path: "Work"),
            safetyBackupDirectory: safety,
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        ).safetyBackup
    }

    private func stagedProfileIDs(_ package: URL, in synced: SyncedDatabase) throws -> Set<UUID> {
        Set(try BackupPackage.stage(package, in: synced.directory.url.appending(path: "Work")).profiles.map(\.id))
    }

    private func liveProfileIDs(_ synced: SyncedDatabase) throws -> Set<UUID> {
        Set(try synced.database.read { db in try Profile.fetchAll(db) }.map(\.id))
    }

    /// A sync write that commits just before the restore is in the safety backup. The engine
    /// writes through the same database writer. `asyncWrite` queues the write at once, so it
    /// commits before the restore transaction starts.
    @Test(arguments: [false, true])
    func theSafetyBackupHoldsAWriteThatCommitsJustBeforeTheRestore(json: Bool) throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (source, data, package) = try restoreSource()
        defer { source.remove() }
        insertProfile(Profile(id: liveID, name: "Live", birthday: testBirthday), into: synced.database)
        let syncedProfile = Profile(id: syncedID, name: "From iCloud", birthday: testBirthday)
        let syncWrite = Mutex<Result<Void, any Error>?>(nil)
        synced.database.asyncWrite { db in
            try Profile.insert { syncedProfile }.execute(db)
        } completion: { _, result in
            syncWrite.withLock { $0 = result }
        }

        let safetyBackup = try importFile(json: json, data: data, package: package, in: synced)

        #expect(syncWrite.withLock { (try? $0?.get()) != nil })
        #expect(try stagedProfileIDs(safetyBackup, in: synced) == [liveID, syncedID])
        #expect(try liveProfileIDs(synced) == [restoredID])
    }

    /// The page copy reads through the connection of the deferred transaction. Before the
    /// first write, that view is the committed state. After a write, SQLite refuses the copy,
    /// so a safety backup can never hold the restored rows. The copy opens, passes
    /// `integrity_check`, and stages as a valid package.
    @Test
    func aBackupInsideAWriteTransactionCopiesTheCommittedState() throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        try synced.database.write { db in
            try Profile.insert { Profile(id: liveID, name: "Live", birthday: testBirthday) }.execute(db)
        }
        let before = synced.directory.url.appending(path: "Before.glistenbackup")
        let after = synced.directory.url.appending(path: "After.glistenbackup")
        var afterError: (any Error)?

        try synced.database.writeWithoutTransaction { db in
            try db.inTransaction(.deferred) {
                try BackupPackage.write(from: db, to: before, now: testNow, appVersion: "1.0", appBuild: "1")
                try Profile.insert { Profile(id: restoredID, name: "Restored", birthday: testBirthday) }.execute(db)
                do {
                    try BackupPackage.write(from: db, to: after, now: testNow, appVersion: "1.0", appBuild: "1")
                } catch {
                    afterError = error
                }
                return .rollback
            }
        }

        #expect((afterError as? DatabaseError)?.resultCode == .SQLITE_BUSY)
        #expect(!FileManager.default.fileExists(atPath: after.path))
        #expect(try stagedProfileIDs(before, in: synced) == [liveID])
        #expect(try liveProfileIDs(synced) == [liveID])
        #expect(BackupPackage.isComplete(before))
        let files = try FileManager.default.contentsOfDirectory(atPath: before.path).sorted()
        #expect(files == [BackupPackage.databaseFilename, BackupPackage.manifestFilename])
        let databaseURL = before.appending(path: BackupPackage.databaseFilename)
        // Bytes 18 and 19 of the header are 1 for a rollback journal and 2 for WAL.
        let header = try Data(contentsOf: databaseURL).prefix(20)
        #expect(Array(header.suffix(2)) == [1, 1])
        var configuration = Configuration()
        configuration.readonly = true
        let copy = try DatabaseQueue(path: databaseURL.path, configuration: configuration)
        defer { try? copy.close() }
        #expect(try copy.read { db in try String.fetchOne(db, sql: "PRAGMA integrity_check") } == "ok")
        #expect(try BackupPackage.readManifest(in: before).migrations == GlistenSchema.migrationIdentifiers)
    }

    /// A restore that fails after the safety backup rolls back. The database is unchanged, and
    /// the safety backup stays as a complete package.
    @Test(arguments: [false, true])
    func aFailedRestoreRollsBackAndKeepsTheSafetyBackup(json: Bool) throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let (source, data, package) = try restoreSource()
        defer { source.remove() }
        insertProfile(Profile(id: liveID, name: "Live", birthday: testBirthday), into: synced.database)
        try synced.database.writeWithoutTransaction { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER glistenTestFail BEFORE INSERT ON profiles
                BEGIN SELECT RAISE(ABORT, 'Test failure'); END
                """)
        }

        #expect(throws: (any Error).self) {
            try importFile(json: json, data: data, package: package, in: synced)
        }

        #expect(try liveProfileIDs(synced) == [liveID])
        let safety = synced.directory.url.appending(path: "Pre-Import Backups")
        let names = try BackupPackage.backupNames(in: safety, prefix: BackupPackage.safetyBackupPrefix)
        let name = try #require(names.first)
        #expect(names.count == 1)
        #expect(try stagedProfileIDs(safety.appending(path: name), in: synced) == [liveID])
    }
}

// MARK: - Metadatabase attach

@MainActor
@Suite(.serialized, .dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
})
struct MetadatabaseAttachTests {
    private func openDatabase(in directory: TemporaryDirectory, attachment: MetadatabaseAttachment) throws -> DatabasePool {
        let database = try DatabasePool(
            path: directory.url.appending(path: "Glisten.sqlite").path,
            configuration: GlistenSync.databaseConfiguration(attachment: attachment)
        )
        try GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        ).migrate(database)
        return database
    }

    private func makeController(in directory: TemporaryDirectory) -> SyncController {
        SyncController(
            accountChangeBackupDirectory: directory.url.appending(path: "Account"),
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    @Test
    func healthyMetadatabaseAttachesAndSyncStarts() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let attachment = MetadatabaseAttachment()
        let database = try openDatabase(in: directory, attachment: attachment)
        defer { try? database.close() }

        #expect(attachment.error == nil)
        let attached = try database.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM pragma_database_list")
        }
        #expect(attached.contains("sqlitedata_icloud"))

        let controller = makeController(in: directory)
        let engine = controller.start(database: database, metadatabaseAttachment: attachment, startImmediately: false)
        #expect(engine != nil)
        #expect(controller.startError == nil)
    }

    /// A damaged metadatabase must not block the main database. The main database opens and
    /// keeps its rows, and sync does not start.
    @Test
    func damagedMetadatabaseStillOpensTheMainDatabaseAndStartsNoSync() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let mainURL = directory.url.appending(path: "Glisten.sqlite")
        // Make a main database with a row first, with no metadatabase.
        do {
            let seed = try DatabaseQueue(path: mainURL.path)
            try GlistenSchema.makeMigrator(
                keyValueStore: FakeKeyValueStore(),
                dependencies: DependencyValues._current,
                eraseOnSchemaChange: false
            ).migrate(seed)
            try seed.write { db in
                try Profile.insert { Profile(id: UUID(-1005), name: "Emma", birthday: testBirthday) }.execute(db)
            }
            try seed.close()
        }
        let metadatabaseURL = directory.url.appending(
            path: ".Glisten.metadata-\(GlistenSync.containerIdentifier).sqlite"
        )
        try Data(repeating: 0x42, count: 4096).write(to: metadatabaseURL)

        let attachment = MetadatabaseAttachment()
        let database = try openDatabase(in: directory, attachment: attachment)
        defer { try? database.close() }

        #expect(attachment.error != nil)
        #expect(try database.read { db in try Profile.fetchAll(db).map(\.name) } == ["Emma"])
        try database.write { db in
            try Profile.insert { Profile(id: UUID(-1006), name: "Noah", birthday: testBirthday) }.execute(db)
        }

        let recorder = LogRecorder()
        let controller = withDependencies {
            $0.glistenLog = recorder.log
        } operation: {
            makeController(in: directory)
        }
        #expect(controller.start(database: database, metadatabaseAttachment: attachment, startImmediately: false) == nil)
        let entry = try #require(recorder.entries.only)
        #expect(entry.category == .sync)
        #expect(entry.message.hasPrefix("iCloud sync did not start, because the sync data cannot be opened."))
        #expect(entry.privateDetail == attachment.error)
        #expect(controller.engine == nil)
        #expect(controller.startError?.hasPrefix("The iCloud sync data cannot be opened") == true)
        // The damaged file is not changed or replaced.
        #expect(try Data(contentsOf: metadatabaseURL) == Data(repeating: 0x42, count: 4096))
    }

    @Test
    func aFailedAttachKeepsTheFirstError() {
        struct First: Error {}
        struct Second: Error {}
        let attachment = MetadatabaseAttachment()
        let queue = try? DatabaseQueue()
        _ = try? queue?.inDatabase { db in
            attachment.attach(to: db) { _ in throw First() }
            attachment.attach(to: db) { _ in throw Second() }
            attachment.attach(to: db) { _ in }
        }
        #expect(attachment.error == String(describing: First()))
    }
}

// MARK: - Backups of a synced database

@MainActor
@Suite(.serialized, .dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
})
struct BackupWithSyncTests {
    /// Both backup kinds copy only the main database: `VACUUM INTO` from the database writer,
    /// and the page copy from inside a write transaction.
    @Test(arguments: [false, true])
    func packageHoldsOnlyAppData(inTransaction: Bool) throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let controller = SyncController(
            accountChangeBackupDirectory: synced.directory.url.appending(path: "Account"),
            appVersion: "1.0",
            appBuild: "1"
        )
        let profileID = UUID(-41)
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
        if inTransaction {
            try synced.database.writeWithoutTransaction { db in
                try db.inTransaction(.deferred) {
                    try BackupPackage.write(from: db, to: package, now: testNow, appVersion: "1.0", appBuild: "1")
                    return .commit
                }
            }
        } else {
            try BackupPackage.write(from: synced.database, to: package, now: testNow, appVersion: "1.0", appBuild: "1")
        }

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

// MARK: - Debug menu sync lines

#if DEBUG_MENU
@MainActor
@Suite(.serialized, .dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct DebugMenuSyncTests {
    private func makeMenu(syncController: SyncController?) -> DebugMenuViewModel {
        DebugMenuViewModel(
            navigationStore: NavigationStore(),
            appVersion: "1.0",
            buildNumber: "1",
            syncController: syncController,
            dismiss: {}
        )
    }

    @Test
    func noControllerShowsNoSyncLines() {
        let menu = makeMenu(syncController: nil)

        #expect(menu.state.syncRows.isEmpty)
        #expect(!menu.state.isSyncNowEnabled)
    }

    @Test
    func stoppedSyncShowsNotRunningAndDisablesSyncNow() async {
        let controller = SyncController(accountChangeBackupDirectory: URL(filePath: "/nonexistent"), appVersion: "1", appBuild: "1")
        let menu = makeMenu(syncController: controller)

        await menu.viewAppeared()

        #expect(menu.state.syncRows.map(\.label) == ["Account", "Engine", "Last Sync End"])
        #expect(menu.state.syncRows.map(\.value) == ["Not checked", "Not Running", "None"])
        #expect(!menu.state.isSyncNowEnabled)

        await menu.syncNowButtonTapped()
        #expect(menu.state.statusMessage?.hasPrefix("Sync failed:") == true)
    }

    @Test func runningSyncShowsTheAccountChange() async throws {
        let synced = try SyncedDatabase()
        defer { synced.remove() }
        let controller = SyncController(
            accountChangeBackupDirectory: synced.directory.url.appending(path: "Account"),
            appVersion: "1",
            appBuild: "1"
        )
        let engine = try #require(controller.start(database: synced.database, startImmediately: false))
        let menu = makeMenu(syncController: controller)
        // An engine that exists but is stopped is not running.
        #expect(!menu.state.isSyncNowEnabled)
        #expect(menu.state.syncRows.first { $0.label == "Engine" }?.value == "Not Running")

        try await engine.start()
        defer { engine.stop() }
        try await waitUntil { menu.state.isSyncNowEnabled }
        #expect(menu.state.isSyncNowEnabled)
        #expect(menu.state.syncRows.first { $0.label == "Engine" }?.value == "Running")

        await controller.syncEngine(engine, accountChanged: .signIn(currentUser: CKRecord.ID(recordName: "new")))
        await menu.viewAppeared()

        let change = try #require(menu.state.syncRows.first { $0.label == "Last Account Change" })
        #expect(change.value.hasPrefix("Sign In, "))
    }
}
#endif

// MARK: - Onboarding

@MainActor
struct OnboardingGuardTests {
    @Test
    func createSheetOpensOnlyWithNoProfiles() {
        let empty = NavigationStore()
        empty.onboardingCompleted(hasProfiles: false)
        #expect(empty.shouldShowOnboardingCreate)

        let synced = NavigationStore()
        synced.onboardingCompleted(hasProfiles: true)
        #expect(!synced.shouldShowOnboardingCreate)
    }

    @Test
    func syncedProfilesCompleteOnboarding() {
        #expect(NavigationStore.shouldCompleteOnboarding(hasCompletedOnboarding: false, hasProfiles: true))
        #expect(!NavigationStore.shouldCompleteOnboarding(hasCompletedOnboarding: false, hasProfiles: false))
        #expect(!NavigationStore.shouldCompleteOnboarding(hasCompletedOnboarding: true, hasProfiles: true))
    }
}

// MARK: - Automatic backups

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct AutomaticBackupTests {
    private func write(in directory: URL, at now: Date) throws -> URL? {
        try AutomaticBackup.writeIfDue(of: currentDatabase, in: directory, now: now, appVersion: "1.0", appBuild: "1")
    }

    @Test
    func firstBackupIsWrittenAtOnce() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        insertProfile(Profile(id: UUID(-1007), name: "Emma", birthday: testBirthday))

        let backup = try #require(try write(in: directory.url, at: testNow))

        #expect(backup.lastPathComponent == "Glisten-Automatic-2026-11-10T10-40-00.000Z.glistenbackup")
    }

    @Test
    func nextBackupWaitsFor24Hours() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        insertProfile(Profile(id: UUID(-1008), name: "Emma", birthday: testBirthday))
        _ = try write(in: directory.url, at: testNow)

        #expect(try write(in: directory.url, at: testNow.addingTimeInterval(23 * 3600)) == nil)
        #expect(try write(in: directory.url, at: testNow.addingTimeInterval(24 * 3600)) != nil)
    }

    @Test
    func onlyTheNewestSevenAreKept() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        insertProfile(Profile(id: UUID(-1009), name: "Emma", birthday: testBirthday))
        try Data("other".utf8).write(to: directory.url.appending(path: "Notes.txt"))

        for day in 0..<9 {
            _ = try write(in: directory.url, at: testNow.addingTimeInterval(Double(day) * 24 * 3600))
        }

        let names = try BackupPackage.backupNames(in: directory.url, prefix: BackupPackage.automaticBackupPrefix)
        #expect(names.count == 7)
        #expect(names.first == "Glisten-Automatic-2026-11-18T10-40-00.000Z.glistenbackup")
        #expect(names.last == "Glisten-Automatic-2026-11-12T10-40-00.000Z.glistenbackup")
        #expect(FileManager.default.fileExists(atPath: directory.url.appending(path: "Notes.txt").path))
    }

    @Test
    func noBackupWhenThereAreNoProfiles() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }

        #expect(try write(in: directory.url, at: testNow) == nil)
    }

    /// A sync delete can commit before the observation reloads `profiles`. The cache still
    /// has a profile, but the database has none. The empty backup must not be kept, and it
    /// must not push out an older good backup.
    @Test
    func emptyDatabaseWithAStaleCacheKeepsTheOldBackups() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        insertProfile(Profile(id: UUID(-1010), name: "Emma", birthday: testBirthday))
        for day in 0..<BackupPackage.automaticBackupLimit {
            _ = try write(in: directory.url, at: testNow.addingTimeInterval(Double(day) * 24 * 3600))
        }
        let before = try BackupPackage.backupNames(in: directory.url, prefix: BackupPackage.automaticBackupPrefix)
        #expect(before.count == BackupPackage.automaticBackupLimit)

        // Delete all profiles, as a sync delete does.
        @Dependency(\.defaultDatabase) var database
        try database.write { db in try Profile.delete().execute(db) }
        #expect(allProfiles().isEmpty)

        let later = testNow.addingTimeInterval(Double(BackupPackage.automaticBackupLimit) * 24 * 3600)
        #expect(try write(in: directory.url, at: later) == nil)

        let after = try BackupPackage.backupNames(in: directory.url, prefix: BackupPackage.automaticBackupPrefix)
        #expect(after == before)
    }

    /// An interrupted write leaves a package with no manifest. It must not stop the backups.
    @Test
    func incompleteNewestBackupDoesNotStopBackups() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        insertProfile(Profile(id: UUID(-1011), name: "Emma", birthday: testBirthday))
        _ = try write(in: directory.url, at: testNow)
        let later = testNow.addingTimeInterval(24 * 3600)
        let partial = directory.url.appending(path: BackupPackage.safetyBackupFilename(
            for: later.addingTimeInterval(-3600),
            prefix: BackupPackage.automaticBackupPrefix
        ))
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: false)
        try Data("partial".utf8).write(to: partial.appending(path: BackupPackage.databaseFilename))

        #expect(try write(in: directory.url, at: testNow.addingTimeInterval(23 * 3600)) == nil)
        #expect(try write(in: directory.url, at: later) != nil)
    }

    /// An incomplete package must not use a retention place, so the limit keeps that many
    /// complete backups. The prune removes the incomplete package.
    @Test
    func incompleteBackupDoesNotPushOutACompleteBackup() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        insertProfile(Profile(id: UUID(-1012), name: "Emma", birthday: testBirthday))
        let limit = BackupPackage.automaticBackupLimit
        for day in 0..<limit {
            #expect(try write(in: directory.url, at: testNow.addingTimeInterval(Double(day) * 24 * 3600)) != nil)
        }
        let partial = directory.url.appending(path: BackupPackage.safetyBackupFilename(
            for: testNow.addingTimeInterval(Double(limit) * 24 * 3600 - 3600),
            prefix: BackupPackage.automaticBackupPrefix
        ))
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: false)
        try Data("partial".utf8).write(to: partial.appending(path: BackupPackage.databaseFilename))

        #expect(try write(in: directory.url, at: testNow.addingTimeInterval(Double(limit) * 24 * 3600)) != nil)

        let names = try BackupPackage.backupNames(in: directory.url, prefix: BackupPackage.automaticBackupPrefix)
        let complete = names.filter { BackupPackage.isComplete(directory.url.appending(path: $0)) }
        #expect(complete.count == limit)
        #expect(names.count == limit)
        #expect(!names.contains(partial.lastPathComponent))
    }

    /// A backup whose name has a time after now, for example after a wrong clock, must not
    /// stop the backups.
    @Test
    func futureBackupDoesNotStopBackups() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        insertProfile(Profile(id: UUID(-1013), name: "Emma", birthday: testBirthday))
        _ = try write(in: directory.url, at: testNow.addingTimeInterval(5 * 24 * 3600))

        #expect(try write(in: directory.url, at: testNow) != nil)
        #expect(try write(in: directory.url, at: testNow.addingTimeInterval(23 * 3600)) == nil)
    }

    @Test
    func filenameDateRoundTrips() throws {
        let name = BackupPackage.safetyBackupFilename(for: testNow, prefix: BackupPackage.automaticBackupPrefix)
        let date = try #require(BackupPackage.backupDate(fromFilename: name, prefix: BackupPackage.automaticBackupPrefix))
        #expect(date == testNow)
        #expect(BackupPackage.backupDate(
            fromFilename: "Glisten-Automatic-garbage.glistenbackup",
            prefix: BackupPackage.automaticBackupPrefix
        ) == nil)
    }
}

// MARK: - The uuid() default migration with sync

@MainActor
@Suite(.serialized, .dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
})
struct IDDefaultSyncTests {
    /// A device that synced before the migration "Add uuid() defaults to the id columns". At the
    /// next start, the engine sees a new schema for each table. Only the primary key changed,
    /// so the engine changes no row and no sync metadata, and sends nothing.
    @Test
    func theMigrationChangesNoRowAndSendsNothing() async throws {
        let synced = try SyncedDatabase(upTo: IDDefaultMigrationTests.predecessor)
        defer { synced.remove() }
        let profileID = UUID(-1)
        let eventID = UUID(-2)
        try await synced.database.write { db in
            try ProfileWrites.insert(Profile.Draft(Profile(id: profileID, name: "Emma", birthday: testBirthday)), in: db)
            try EventWrites.insert(BrushingEvent.Draft(BrushingEvent(id: eventID, profileID: profileID, timestamp: testNow)), in: db)
            try LedgerWrites.insert(
                [
                    TokenLedgerEntry.Draft(
                        TokenLedgerEntry(
                            id: UUID(-3),
                            profileID: profileID,
                            amount: 1,
                            reason: .brushSession,
                            timestamp: testNow,
                            brushingEventID: eventID
                        )
                    )
                ],
                in: db
            )
            try ProfileAlbumSelection.insert {
                ProfileAlbumSelection.Draft(ProfileAlbumSelection(id: UUID(-4), profileID: profileID, localIdentifier: "album"))
            }
            .execute(db)
        }
        let controller = SyncController(
            accountChangeBackupDirectory: synced.directory.url.appending(path: "Account Change Backups"),
            appVersion: "1.0",
            appBuild: "1"
        )
        let engine = try #require(controller.start(database: synced.database, startImmediately: false))
        try await engine.start()
        defer { engine.stop() }
        try await engine.syncChanges()
        engine.stop()
        let metadataBefore = try await metadata(synced)
        let rowsBefore = try await rows(synced)
        #expect(try await cachedSchemas(synced).allSatisfy { !$0.contains("uuid()") })
        try #require(metadataBefore.count == 4)
        #expect(metadataBefore.allSatisfy { $0.hasLastKnownServerRecord })

        try synced.migrateAll()
        try await engine.start()
        try await engine.syncChanges()

        // The engine saw the new schema of each table.
        let schemasAfter = try await cachedSchemas(synced)
        #expect(schemasAfter.count == 4)
        #expect(schemasAfter.allSatisfy { $0.contains("DEFAULT (uuid())") })
        #expect(try await rows(synced) == rowsBefore)
        let metadataAfter = try await metadata(synced)
        #expect(metadataAfter.map(\.recordPrimaryKey) == metadataBefore.map(\.recordPrimaryKey))
        #expect(metadataAfter.map(\.userModificationTime) == metadataBefore.map(\.userModificationTime))
        // A send would give each sent record a new change tag.
        #expect(
            metadataAfter.map(\.lastKnownServerRecord?.recordChangeTag)
                == metadataBefore.map(\.lastKnownServerRecord?.recordChangeTag)
        )
    }

    private struct Rows: Equatable {
        let profiles: [Profile]
        let events: [BrushingEvent]
        let entries: [TokenLedgerEntry]
        let selections: [ProfileAlbumSelection]
    }

    private func rows(_ synced: SyncedDatabase) async throws -> Rows {
        try await synced.database.read { db in
            Rows(
                profiles: try Profile.fetchAll(db),
                events: try BrushingEvent.fetchAll(db),
                entries: try TokenLedgerEntry.fetchAll(db),
                selections: try ProfileAlbumSelection.fetchAll(db)
            )
        }
    }

    /// The table schemas that the engine stored at its last start.
    private func cachedSchemas(_ synced: SyncedDatabase) async throws -> [String] {
        try await synced.database.write { db in
            try #sql(#"SELECT "schema" FROM "sqlitedata_icloud_recordTypes""#, as: String.self).fetchAll(db)
        }
    }

    private func metadata(_ synced: SyncedDatabase) async throws -> [SyncMetadata] {
        // The metadatabase is attached on the write connection.
        try await synced.database.write { db in
            try SyncMetadata.order(by: \.recordPrimaryKey).fetchAll(db)
        }
    }
}
