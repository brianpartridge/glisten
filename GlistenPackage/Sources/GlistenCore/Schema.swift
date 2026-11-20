//
//  Schema.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

// MARK: - Bootstrap

extension DependencyValues {
    /// Opens the database, runs all migrations, and sets `defaultDatabase`.
    ///
    /// The live app uses a file. Tests and previews use an in-memory database, so a test run
    /// leaves no file behind. The legacy import reads from `keyValueStore`, so set that
    /// dependency before you call this function if a test needs legacy data.
    public mutating func bootstrapDatabase() throws {
        let database = try makeDatabase()
        let keyValueStore = self.keyValueStore
        var migrator = DatabaseMigrator()
        #if targetEnvironment(simulator)
        migrator.eraseDatabaseOnSchemaChange = true
        #endif

        migrator.registerMigration("Create 'profiles' and 'brushingEvents' tables") { db in
            try #sql("""
                CREATE TABLE "profiles" (
                    "id" TEXT PRIMARY KEY NOT NULL,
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
                    "eveningMinute" INTEGER NOT NULL DEFAULT 0
                ) STRICT
                """)
                .execute(db)

            try #sql("""
                CREATE TABLE "brushingEvents" (
                    "id" TEXT PRIMARY KEY NOT NULL,
                    "profileID" TEXT NOT NULL REFERENCES "profiles"("id") ON DELETE CASCADE,
                    "timestamp" TEXT NOT NULL DEFAULT '',
                    "photoLocalIdentifier" TEXT
                ) STRICT
                """)
                .execute(db)

            try #sql("""
                CREATE INDEX "index_brushingEvents_on_profileID"
                ON "brushingEvents"("profileID")
                """)
                .execute(db)
        }

        migrator.registerMigration("Migrate UserDefaults JSON to SQLite") { db in
            guard let data = keyValueStore.data(forKey: "brushing.profiles"),
                  let legacyProfiles = try? JSONDecoder().decode([LegacyProfile].self, from: data),
                  !legacyProfiles.isEmpty
            else { return }

            for legacy in legacyProfiles {
                let profile = Profile(
                    id: legacy.id,
                    name: legacy.name,
                    birthday: legacy.birthday,
                    avatarImageData: legacy.avatarImageData,
                    selectedAlbumIdentifier: legacy.selectedAlbumIdentifier,
                    imageRevealStyle: ImageRevealStyle(rawValue: legacy.imageRevealStyle) ?? .bubbles,
                    tintColor: ProfileColor(rawValue: legacy.tintColor) ?? .blue,
                    brushingReminder: BrushingReminder(
                        morningEnabled: legacy.brushingReminder.morningEnabled,
                        morningHour: legacy.brushingReminder.morningHour,
                        morningMinute: legacy.brushingReminder.morningMinute,
                        eveningEnabled: legacy.brushingReminder.eveningEnabled,
                        eveningHour: legacy.brushingReminder.eveningHour,
                        eveningMinute: legacy.brushingReminder.eveningMinute
                    )
                )
                try Profile.insert { profile }.execute(db)

                for event in legacy.brushingEvents {
                    // Name only the columns that exist at this migration. A full-row insert
                    // also names columns that later migrations add, and then fails.
                    try BrushingEvent.insert {
                        ($0.id, $0.profileID, $0.timestamp, $0.photoLocalIdentifier)
                    } values: {
                        (event.id, legacy.id, event.timestamp, event.photoLocalIdentifier)
                    }
                    .execute(db)
                }
            }
        }

        migrator.registerMigration("Add isStreakKeeper to brushingEvents and create tokenLedgerEntries") { db in
            try #sql("""
                ALTER TABLE "brushingEvents"
                ADD COLUMN "isStreakKeeper" INTEGER NOT NULL DEFAULT 0
                """)
                .execute(db)

            try #sql("""
                CREATE TABLE "tokenLedgerEntries" (
                    "id" TEXT PRIMARY KEY NOT NULL,
                    "profileID" TEXT NOT NULL REFERENCES "profiles"("id") ON DELETE CASCADE,
                    "amount" INTEGER NOT NULL DEFAULT 0,
                    "reason" TEXT NOT NULL DEFAULT '',
                    "timestamp" TEXT NOT NULL DEFAULT ''
                ) STRICT
                """)
                .execute(db)

            try #sql("""
                CREATE INDEX "index_tokenLedgerEntries_on_profileID"
                ON "tokenLedgerEntries"("profileID")
                """)
                .execute(db)
        }

        migrator.registerMigration("Add brushingEventID to tokenLedgerEntries") { db in
            try #sql("""
                ALTER TABLE "tokenLedgerEntries"
                ADD COLUMN "brushingEventID" TEXT REFERENCES "brushingEvents"("id") ON DELETE SET NULL
                """)
                .execute(db)
        }

        try migrator.migrate(database)
        defaultDatabase = database
    }

    /// A file database in the live app, and an in-memory database in tests and previews.
    private func makeDatabase() throws -> any DatabaseWriter {
        switch context {
        case .live:
            try SQLiteData.defaultDatabase()
        case .preview, .test:
            try DatabaseQueue()
        }
    }
}

// MARK: - App entry point helper

public func bootstrapGlisten() {
    prepareDependencies {
        try! $0.bootstrapDatabase()
    }
}

// MARK: - Legacy decoder (frozen against future Profile changes)

struct LegacyProfile: Codable {
    let id: UUID
    var name: String
    var birthday: Date
    var avatarImageData: Data?
    var selectedAlbumIdentifier: String?
    var imageRevealStyle: String
    var tintColor: String
    var brushingEvents: [LegacyBrushingEvent]
    var brushingReminder: LegacyBrushingReminder

    init(
        id: UUID, name: String, birthday: Date, avatarImageData: Data?,
        selectedAlbumIdentifier: String?, imageRevealStyle: String, tintColor: String,
        brushingEvents: [LegacyBrushingEvent], brushingReminder: LegacyBrushingReminder
    ) {
        self.id = id; self.name = name; self.birthday = birthday
        self.avatarImageData = avatarImageData; self.selectedAlbumIdentifier = selectedAlbumIdentifier
        self.imageRevealStyle = imageRevealStyle; self.tintColor = tintColor
        self.brushingEvents = brushingEvents; self.brushingReminder = brushingReminder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        birthday = try container.decodeIfPresent(Date.self, forKey: .birthday) ?? Date()
        avatarImageData = try container.decodeIfPresent(Data.self, forKey: .avatarImageData)
        selectedAlbumIdentifier = try container.decodeIfPresent(String.self, forKey: .selectedAlbumIdentifier)
        imageRevealStyle = try container.decode(String.self, forKey: .imageRevealStyle)
        tintColor = try container.decode(String.self, forKey: .tintColor)
        brushingEvents = try container.decode([LegacyBrushingEvent].self, forKey: .brushingEvents)
        brushingReminder = try container.decodeIfPresent(LegacyBrushingReminder.self, forKey: .brushingReminder) ?? .default
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, birthday, avatarImageData, selectedAlbumIdentifier
        case imageRevealStyle, tintColor, brushingEvents, brushingReminder
    }
}

struct LegacyBrushingEvent: Codable {
    let id: UUID
    var timestamp: Date
    var photoLocalIdentifier: String?
}

struct LegacyBrushingReminder: Codable {
    var morningEnabled: Bool
    var morningHour: Int
    var morningMinute: Int
    var eveningEnabled: Bool
    var eveningHour: Int
    var eveningMinute: Int

    static let `default` = LegacyBrushingReminder(
        morningEnabled: false, morningHour: 7, morningMinute: 0,
        eveningEnabled: false, eveningHour: 19, eveningMinute: 0
    )
}
