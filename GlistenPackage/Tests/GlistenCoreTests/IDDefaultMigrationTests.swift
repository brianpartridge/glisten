//
//  IDDefaultMigrationTests.swift
//  GlistenCoreTests
//
//  The migration "Add uuid() defaults to the id columns" and the inserts of drafts with no id.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import GRDB
import SQLiteData
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct IDDefaultMigrationTests {
    static let migration = "Add uuid() defaults to the id columns"
    static let predecessor = "Add photo cloud identifiers: profileAlbumSelections and brushingEvents.photoCloudIdentifier"

    @Selection
    struct ColumnInfo: Equatable {
        let name: String
        let type: String
        let isNotNull: Bool
        let defaultValue: String?
        let primaryKey: Int
    }

    private struct TableShape: Equatable {
        let columns: [ColumnInfo]
        let indexes: [String]
        let foreignKeys: [String]
    }

    private func shape(of table: String, in db: Database) throws -> TableShape {
        let columns = try #sql(
            """
            SELECT "name", "type", "notnull", "dflt_value", "pk" FROM pragma_table_info(\(bind: table))
            ORDER BY "cid"
            """,
            as: ColumnInfo.self
        )
        .fetchAll(db)
        let indexes = try #sql(
            """
            SELECT "list"."name" || ' unique ' || "list"."unique" || ' on ' || "info"."name"
            FROM pragma_index_list(\(bind: table)) AS "list"
            JOIN pragma_index_info("list"."name") AS "info"
            ORDER BY 1
            """,
            as: String.self
        )
        .fetchAll(db)
        let foreignKeys = try #sql(
            """
            SELECT "from" || ' -> ' || "table" || '.' || "to" || ' ON DELETE ' || "on_delete"
            FROM pragma_foreign_key_list(\(bind: table))
            ORDER BY "from"
            """,
            as: String.self
        )
        .fetchAll(db)
        return TableShape(columns: columns, indexes: indexes, foreignKeys: foreignKeys)
    }

    private func olderDatabase() throws -> DatabaseQueue {
        let older = try DatabaseQueue()
        try GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        ).migrate(older, upTo: Self.predecessor)
        return older
    }

    private func migrateAll(_ database: DatabaseQueue) throws {
        try GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        ).migrate(database)
    }

    @Test
    func theMigrationRunsRightAfterItsPredecessor() throws {
        let identifiers = GlistenSchema.migrationIdentifiers
        let predecessor = try #require(identifiers.firstIndex(of: Self.predecessor))
        let migration = try #require(identifiers.firstIndex(of: Self.migration))
        #expect(migration == predecessor + 1)
    }

    /// Only the default of each id column changes. Each other column, each index, and each
    /// foreign key stays the same.
    @Test
    func theMigrationChangesOnlyTheIDDefault() throws {
        let database = try olderDatabase()
        let before = try database.read { db in
            try GlistenSync.tableNames.map { try shape(of: $0, in: db) }
        }

        try migrateAll(database)

        let after = try database.read { db in
            try GlistenSync.tableNames.map { try shape(of: $0, in: db) }
        }
        try #require(before.count == 4)
        for (old, new) in zip(before, after) {
            #expect(new.indexes == old.indexes)
            #expect(new.foreignKeys == old.foreignKeys)
            #expect(new.columns.map(\.name) == old.columns.map(\.name))
            let oldID = try #require(old.columns.first)
            let newID = try #require(new.columns.first)
            #expect(oldID.name == "id")
            #expect(oldID.defaultValue == nil)
            #expect(newID == ColumnInfo(name: "id", type: "TEXT", isNotNull: true, defaultValue: "uuid()", primaryKey: 1))
            #expect(Array(new.columns.dropFirst()) == Array(old.columns.dropFirst()))
        }
    }

    /// The rebuild keeps each row, and the foreign keys still link the rows.
    @Test
    func theMigrationKeepsEachRow() throws {
        let database = try olderDatabase()
        let profile = Profile(id: UUID(-1), name: "Ada", birthday: testBirthday, lastCelebratedMilestone: 7)
        let event = BrushingEvent(id: UUID(-2), profileID: profile.id, timestamp: testNow, photoCloudIdentifier: "cloud")
        let entry = TokenLedgerEntry(
            id: UUID(-3),
            profileID: profile.id,
            amount: 1,
            reason: .brushSession,
            timestamp: testNow,
            brushingEventID: event.id
        )
        let selection = ProfileAlbumSelection(id: UUID(-4), profileID: profile.id, localIdentifier: "album", createdAt: testNow)
        try database.write { db in
            try ProfileWrites.insert(Profile.Draft(profile), in: db)
            try EventWrites.insert(BrushingEvent.Draft(event), in: db)
            try LedgerWrites.insert([TokenLedgerEntry.Draft(entry)], in: db)
            try ProfileAlbumSelection.insert { ProfileAlbumSelection.Draft(selection) }.execute(db)
        }

        try migrateAll(database)

        let stored = try database.read { db in
            (
                try Profile.fetchAll(db),
                try BrushingEvent.fetchAll(db),
                try TokenLedgerEntry.fetchAll(db),
                try ProfileAlbumSelection.fetchAll(db)
            )
        }
        #expect(stored.0 == [profile])
        #expect(stored.1 == [event])
        #expect(stored.2 == [entry])
        #expect(stored.3 == [selection])
        // The cascade still works after the rebuild.
        try database.write { db in try ProfileWrites.delete(profile.id, in: db) }
        let counts = try database.read { db in
            [try BrushingEvent.fetchCount(db), try TokenLedgerEntry.fetchCount(db), try ProfileAlbumSelection.fetchCount(db)]
        }
        #expect(counts == [0, 0, 0])
    }

    /// A database with no test function uses the SQLite built-in `uuid()`, as the live app and
    /// previews do. It gives a new lowercase UUID for each row.
    @Test
    func theBuiltInUUIDFunctionGivesEachDraftANewID() throws {
        let database = try DatabaseQueue()
        try migrateAll(database)

        let profiles = try database.write { db in
            [
                try ProfileWrites.insert(Profile.Draft(name: "Ada", birthday: testBirthday), in: db),
                try ProfileWrites.insert(Profile.Draft(name: "Bo", birthday: testBirthday), in: db)
            ]
        }

        try #require(profiles.count == 2)
        #expect(profiles[0].id != profiles[1].id)
        let stored = try database.read { db in
            try #sql(#"SELECT "id" FROM "profiles" ORDER BY "name""#, as: String.self).fetchAll(db)
        }
        #expect(stored == profiles.map { $0.id.uuidString.lowercased() })
    }

    /// The test database replaces `uuid()` with `@Dependency(\.uuid)`, so a test knows each id.
    @Test
    func theTestDatabaseGivesIDsFromTheUUIDDependency() throws {
        let profile = try #require(insertProfile(Profile.Draft(name: "Ada", birthday: testBirthday)))
        let event = try #require(insertEvent(BrushingEvent.Draft(profileID: profile.id, timestamp: testNow)))
        let entries = insertLedgerEntries([
            TokenLedgerEntry.Draft(profileID: profile.id, amount: 1, reason: .brushSession, timestamp: testNow)
        ])

        #expect(profile.id == UUID(0))
        #expect(event.id == UUID(1))
        #expect(entries.map(\.id) == [UUID(2)])
        #expect(storedProfile(UUID(0)) == profile)
    }

    /// A draft with an id keeps it.
    @Test
    func aDraftWithAnIDKeepsIt() throws {
        let profile = try #require(insertProfile(Profile.Draft(Profile(id: UUID(-9), name: "Ada", birthday: testBirthday))))

        #expect(profile.id == UUID(-9))
        #expect(storedProfile(UUID(-9)) == profile)
    }
}
