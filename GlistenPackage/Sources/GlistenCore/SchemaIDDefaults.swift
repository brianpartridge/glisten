//
//  SchemaIDDefaults.swift
//  Glisten
//

import Dependencies
import Foundation
import GRDB
import SQLiteData

extension GlistenSchema {
    /// The migration "Add uuid() defaults to the id columns". It rebuilds the four synced tables,
    /// because SQLite cannot add a default to a column. Only the `id` column changes: it gets
    /// `NOT NULL ON CONFLICT REPLACE DEFAULT (uuid())`, the form that SQLiteData documents. So an
    /// insert of a draft with no id gets a new id from the database.
    ///
    /// Each other column keeps its name, type, constraints, and position. The rows and the
    /// indexes are copied. GRDB runs a migration with the foreign keys off and checks them at the
    /// end, so the drop of a table deletes no child row.
    ///
    /// The sync engine sees a schema change of each table. Only the primary key column changed,
    /// so the engine changes no row and sends nothing. `IDDefaultSyncTests` checks this.
    static func addIDDefaults(_ db: Database) throws {
        for table in rebuiltTables {
            try rebuild(table.name, columns: table.columns, columnNames: table.columnNames, index: table.index, in: db)
        }
    }

    /// A table that the migration rebuilds: its columns, the names to copy, and its index.
    private struct RebuiltTable {
        let name: String
        let columns: String
        let columnNames: String
        var index: String?

        init(_ name: String, columns: String, columnNames: String, index: String? = nil) {
            self.name = name
            self.columns = columns
            self.columnNames = columnNames
            self.index = index
        }
    }

    /// The four synced tables, with the current columns. Never change this list: it is part of a
    /// shipped migration.
    private static let rebuiltTables: [RebuiltTable] = [
        RebuiltTable(
            "profiles",
            columns: """
                "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
                "name" TEXT NOT NULL DEFAULT '',
                "birthday" TEXT NOT NULL DEFAULT '',
                "avatarImageData" BLOB,
                "selectedAlbumIdentifier" TEXT,
                "imageRevealStyle" TEXT,
                "tintColor" TEXT,
                "morningEnabled" INTEGER NOT NULL DEFAULT 0,
                "morningHour" INTEGER NOT NULL DEFAULT 7,
                "morningMinute" INTEGER NOT NULL DEFAULT 0,
                "eveningEnabled" INTEGER NOT NULL DEFAULT 0,
                "eveningHour" INTEGER NOT NULL DEFAULT 19,
                "eveningMinute" INTEGER NOT NULL DEFAULT 0,
                "lastCelebratedMilestone" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                "celebratedStreakStart" TEXT
                """,
            columnNames: """
                "id", "name", "birthday", "avatarImageData", "selectedAlbumIdentifier",
                "imageRevealStyle", "tintColor", "morningEnabled", "morningHour", "morningMinute",
                "eveningEnabled", "eveningHour", "eveningMinute", "lastCelebratedMilestone",
                "celebratedStreakStart"
                """
        ),
        RebuiltTable(
            "brushingEvents",
            columns: """
                "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
                "profileID" TEXT NOT NULL REFERENCES "profiles"("id") ON DELETE CASCADE,
                "timestamp" TEXT NOT NULL DEFAULT '',
                "photoLocalIdentifier" TEXT,
                "isStreakKeeper" INTEGER NOT NULL DEFAULT 0,
                "photoCloudIdentifier" TEXT
                """,
            columnNames: """
                "id", "profileID", "timestamp", "photoLocalIdentifier", "isStreakKeeper",
                "photoCloudIdentifier"
                """,
            index: #"CREATE INDEX "index_brushingEvents_on_profileID" ON "brushingEvents"("profileID")"#
        ),
        RebuiltTable(
            "tokenLedgerEntries",
            columns: """
                "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
                "profileID" TEXT NOT NULL REFERENCES "profiles"("id") ON DELETE CASCADE,
                "amount" INTEGER NOT NULL DEFAULT 0,
                "reason" TEXT NOT NULL DEFAULT '',
                "timestamp" TEXT NOT NULL DEFAULT '',
                "brushingEventID" TEXT REFERENCES "brushingEvents"("id") ON DELETE SET NULL
                """,
            columnNames: """
                "id", "profileID", "amount", "reason", "timestamp", "brushingEventID"
                """,
            index: #"CREATE INDEX "index_tokenLedgerEntries_on_profileID" ON "tokenLedgerEntries"("profileID")"#
        ),
        RebuiltTable(
            "profileAlbumSelections",
            columns: """
                "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
                "profileID" TEXT NOT NULL REFERENCES "profiles"("id") ON DELETE CASCADE,
                "localIdentifier" TEXT NOT NULL DEFAULT '',
                "cloudIdentifier" TEXT,
                "smartAlbumSubtype" INTEGER,
                "createdAt" TEXT
                """,
            columnNames: """
                "id", "profileID", "localIdentifier", "cloudIdentifier", "smartAlbumSubtype", "createdAt"
                """,
            index: #"CREATE INDEX "index_profileAlbumSelections_on_profileID" ON "profileAlbumSelections"("profileID")"#
        )
    ]

    /// Makes `new_<table>` with `columns`, copies the rows by `columnNames`, drops the old table,
    /// renames the new table, and makes `index` again.
    private static func rebuild(
        _ table: String,
        columns: String,
        columnNames: String,
        index: String? = nil,
        in db: Database
    ) throws {
        try #sql("CREATE TABLE \(quote: "new_" + table) (\(raw: columns)) STRICT").execute(db)
        try #sql("""
            INSERT INTO \(quote: "new_" + table) (\(raw: columnNames))
            SELECT \(raw: columnNames) FROM \(quote: table)
            """)
            .execute(db)
        try #sql("DROP TABLE \(quote: table)").execute(db)
        try #sql("ALTER TABLE \(quote: "new_" + table) RENAME TO \(quote: table)").execute(db)
        if let index {
            try #sql("\(raw: index)").execute(db)
        }
    }
}

// MARK: - Test uuid() function

extension Configuration {
    /// Replaces the SQL `uuid()` function of each connection with `generator`, so the `uuid()`
    /// default of an id column gives the same ids as `@Dependency(\.uuid)`. Only a test
    /// database calls it. The live app and previews use the SQLite built-in `uuid()`.
    ///
    /// The bootstrap captures the generator, because the function runs on the database queue,
    /// where a `@Dependency` read can get the default value. So a test sets `$0.uuid` before
    /// `bootstrapDatabase()`. With no override, the test value of `uuid` reports an issue
    /// when an insert uses the default.
    ///
    /// The text is lowercase, as StructuredQueries writes a UUID.
    mutating func addTestUUIDFunction(_ generator: UUIDGenerator) {
        // GRDB call: SQLiteData's `@DatabaseFunction` cannot capture a generator.
        let function = DatabaseFunction("uuid", argumentCount: 0, pure: false) { _ in
            generator().uuidString.lowercased()
        }
        prepareDatabase { db in
            db.add(function: function)
        }
    }
}
