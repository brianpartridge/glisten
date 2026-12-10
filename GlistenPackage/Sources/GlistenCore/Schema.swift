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
    ///
    /// If opening or migrating fails, this function throws and does not set `defaultDatabase`.
    public mutating func bootstrapDatabase() throws {
        try bootstrapDatabase(makeDatabase())
    }

    /// Runs all migrations on `database`, then sets `defaultDatabase` to it.
    ///
    /// `defaultDatabase` is set only after all migrations succeed. Tests pass a database here
    /// to force a failure.
    mutating func bootstrapDatabase(_ database: any DatabaseWriter) throws {
        #if targetEnvironment(simulator)
        let eraseOnSchemaChange = true
        #else
        let eraseOnSchemaChange = false
        #endif
        let migrator = GlistenSchema.makeMigrator(
            keyValueStore: keyValueStore,
            dependencies: self,
            eraseOnSchemaChange: eraseOnSchemaChange
        )
        try migrator.migrate(database)
        defaultDatabase = database
    }

    /// A file database in the live app, and an in-memory database in tests and previews.
    ///
    /// The live database attaches the CloudKit metadatabase on each connection, so the sync
    /// engine can start later. The metadatabase is a separate file. A backup (`VACUUM INTO`)
    /// copies only the main database. Tests and previews attach nothing.
    ///
    /// A failed attach does not throw. A damaged metadatabase must not block good app data.
    /// `GlistenSync.liveMetadatabaseAttachment` records the failure, and sync does not start.
    ///
    /// A DEBUG build traces the SQL of the live app and of previews. See `traceQueriesInDebug`.
    private func makeDatabase() throws -> any DatabaseWriter {
        switch context {
        case .live:
            var configuration = GlistenSync.databaseConfiguration(
                attachment: GlistenSync.liveMetadatabaseAttachment
            )
            configuration.traceQueriesInDebug(context: .live)
            return try SQLiteData.defaultDatabase(configuration: configuration)
        case .preview:
            var configuration = Configuration()
            configuration.traceQueriesInDebug(context: .preview)
            return try DatabaseQueue(configuration: configuration)
        case .test:
            var configuration = Configuration()
            configuration.addTestUUIDFunction(uuid)
            return try DatabaseQueue(configuration: configuration)
        }
    }
}

// MARK: - Migrations

/// The schema of the Glisten database: all migrations, in order.
enum GlistenSchema {
    /// The identifiers of all migrations, in the order that they run.
    static var migrationIdentifiers: [String] {
        makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues(),
            eraseOnSchemaChange: false
        ).migrations
    }

    /// Makes the migrator with all migrations.
    ///
    /// - Parameters:
    ///   - keyValueStore: The store that the data migrations read old values from. A backup
    ///     import passes an empty store, so live defaults never go into a restored file.
    ///   - dependencies: Gives "now" and the calendar to the data migrations. They are read
    ///     only when a data migration runs.
    ///   - eraseOnSchemaChange: Erases the database when the applied migrations differ from
    ///     these. Only the live simulator database sets it.
    static func makeMigrator( // swiftlint:disable:this function_body_length
        keyValueStore: any KeyValueStore,
        dependencies: DependencyValues,
        eraseOnSchemaChange: Bool
    ) -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.eraseDatabaseOnSchemaChange = eraseOnSchemaChange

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
            // A profile with no birthday gets "now" from the same dependencies as the store.
            // `@Dependency` inside the decoder would read the outer values instead, because
            // `prepareDependencies` and the `.dependencies` trait apply `$0` only after this returns.
            let decoder = JSONDecoder()
            decoder.userInfo[LegacyProfile.birthdayFallbackKey] = LegacyProfile.BirthdayFallback {
                dependencies.date.now
            }
            guard let data = keyValueStore.data(forKey: "brushing.profiles"),
                  let legacyProfiles = try? decoder.decode([LegacyProfile].self, from: data),
                  !legacyProfiles.isEmpty
            else { return }

            for legacy in legacyProfiles {
                let reminder = legacy.brushingReminder
                // Name only the columns that exist at this migration. A full-row insert
                // also names columns that later migrations add, and then fails.
                try Profile.insert {
                    (
                        $0.id,
                        $0.name,
                        $0.birthday,
                        $0.avatarImageData,
                        $0.selectedAlbumIdentifier,
                        $0.imageRevealStyle,
                        $0.tintColor,
                        $0.brushingReminder.morningEnabled,
                        $0.brushingReminder.morningHour,
                        $0.brushingReminder.morningMinute,
                        $0.brushingReminder.eveningEnabled,
                        $0.brushingReminder.eveningHour,
                        $0.brushingReminder.eveningMinute
                    )
                } values: {
                    (
                        legacy.id,
                        legacy.name,
                        legacy.birthday,
                        legacy.avatarImageData,
                        legacy.selectedAlbumIdentifier,
                        ImageRevealStyle(knownRawValue: legacy.imageRevealStyle) ?? .bubbles,
                        ProfileColor(knownRawValue: legacy.tintColor) ?? .blue,
                        reminder.morningEnabled,
                        reminder.morningHour,
                        reminder.morningMinute,
                        reminder.eveningEnabled,
                        reminder.eveningHour,
                        reminder.eveningMinute
                    )
                }
                .execute(db)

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

        migrator.registerMigration("Add lastCelebratedMilestone to profiles") { db in
            try #sql("""
                ALTER TABLE "profiles"
                ADD COLUMN "lastCelebratedMilestone" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0
                """)
                .execute(db)

            try #sql("""
                ALTER TABLE "profiles"
                ADD COLUMN "celebratedStreakStart" TEXT
                """)
                .execute(db)

            // Carry over the old record from the key-value store one time, so a current user
            // does not see old celebrations again. The old record has no streak, so it goes to
            // the most recent run of complete days. Name the columns: see the legacy import.
            let profileIDs = try Profile.select(\.id).fetchAll(db)
            for profileID in profileIDs {
                let milestone = keyValueStore.integer(forKey: "streakMilestone.\(profileID.uuidString)")
                guard milestone > 0 else { continue }
                let rows = try BrushingEvent
                    .where { $0.profileID.eq(profileID) }
                    .select { ($0.id, $0.timestamp) }
                    .fetchAll(db)
                let streakStart = StreakMilestoneCalculations.latestRunStart(
                    events: rows.map { BrushingEvent(id: $0.0, profileID: profileID, timestamp: $0.1) },
                    calendar: dependencies.calendar
                )
                try Profile
                    .where { $0.id.eq(profileID) }
                    .update {
                        $0.lastCelebratedMilestone = milestone
                        $0.celebratedStreakStart = streakStart
                    }
                    .execute(db)
            }
        }

        migrator.registerMigration("Set NULL imageRevealStyle and tintColor in profiles to defaults") { db in
            // Both columns allow NULL, and a rebuild with NOT NULL would change the synced
            // schema. The enum decoders read NULL as the default too, for a NULL that iCloud
            // sync writes later. Issue #91.
            try Profile
                .where { #sql("\($0.imageRevealStyle) IS NULL") }
                .update { $0.imageRevealStyle = ImageRevealStyle.bubbles }
                .execute(db)
            try Profile
                .where { #sql("\($0.tintColor) IS NULL") }
                .update { $0.tintColor = ProfileColor.blue }
                .execute(db)
        }

        migrator.registerMigration("Add photo cloud identifiers: profileAlbumSelections and brushingEvents.photoCloudIdentifier") { db in
            // Issue #96. A Photos local identifier names an item on one device only. The cloud
            // identifier is the same text on each device. Sync rules: new columns are nullable,
            // and each NOT NULL column that is not a key has a default.
            try #sql("""
                CREATE TABLE "profileAlbumSelections" (
                    "id" TEXT PRIMARY KEY NOT NULL,
                    "profileID" TEXT NOT NULL REFERENCES "profiles"("id") ON DELETE CASCADE,
                    "localIdentifier" TEXT NOT NULL DEFAULT '',
                    "cloudIdentifier" TEXT,
                    "smartAlbumSubtype" INTEGER,
                    "createdAt" TEXT
                ) STRICT
                """)
                .execute(db)

            try #sql("""
                CREATE INDEX "index_profileAlbumSelections_on_profileID"
                ON "profileAlbumSelections"("profileID")
                """)
                .execute(db)

            try #sql("""
                ALTER TABLE "brushingEvents"
                ADD COLUMN "photoCloudIdentifier" TEXT
                """)
                .execute(db)
        }

        migrator.registerMigration("Add uuid() defaults to the id columns") { db in
            try addIDDefaults(db)
        }

        return migrator
    }
}

// MARK: - App entry point helper

/// Opens and migrates the app database. Call it one time, at app launch.
///
/// Throws the error if the database cannot be opened or a migration fails. Then no database
/// is set, so the caller must not create `AppModel` or any view model. Show an error
/// screen in place of the app. Never continue with an empty or temporary database, because
/// the user could then write new data over the data that is still on the device.
///
/// In the live app, this also starts iCloud sync through `syncController`. A sync error does
/// not throw: the controller keeps the error, and the app keeps working with the same
/// database. Tests and previews start no sync engine.
@MainActor
public func bootstrapGlisten(syncController: SyncController? = nil) throws {
    try prepareDependencies {
        try $0.bootstrapDatabase()
    }
    @Dependency(\.context) var context
    guard context == .live, let syncController else { return }
    @Dependency(\.defaultDatabase) var database
    if let engine = syncController.start(
        database: database,
        metadatabaseAttachment: GlistenSync.liveMetadatabaseAttachment
    ) {
        prepareDependencies {
            $0.defaultSyncEngine = engine
        }
    }
}

// MARK: - Legacy decoder (frozen against future Profile changes)

/// One profile in the JSON of the app versions before SQLite.
///
/// This type is frozen. Do not change its fields or its coding keys. Two readers decode data
/// that old app versions wrote, and that data never changes:
/// - The second migration reads the `brushing.profiles` value from the key-value store one time.
///   A device that updates from a very old version still has it.
/// - The import of a legacy export file, a bare JSON array of profiles.
///
/// The `@Table` structs change with the schema, so they cannot decode old data. A change here
/// makes old data fail to decode, or decode with wrong values.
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
        // Old files have no birthday. The fallback is "now": from the decoder's
        // `birthdayFallbackKey` when set, otherwise from the date dependency.
        if let birthday = try container.decodeIfPresent(Date.self, forKey: .birthday) {
            self.birthday = birthday
        } else if let fallback = decoder.userInfo[Self.birthdayFallbackKey] as? BirthdayFallback {
            self.birthday = fallback.now()
        } else {
            @Dependency(\.date.now) var now
            self.birthday = now
        }
        avatarImageData = try container.decodeIfPresent(Data.self, forKey: .avatarImageData)
        selectedAlbumIdentifier = try container.decodeIfPresent(String.self, forKey: .selectedAlbumIdentifier)
        imageRevealStyle = try container.decode(String.self, forKey: .imageRevealStyle)
        tintColor = try container.decode(String.self, forKey: .tintColor)
        brushingEvents = try container.decode([LegacyBrushingEvent].self, forKey: .brushingEvents)
        brushingReminder = try container.decodeIfPresent(LegacyBrushingReminder.self, forKey: .brushingReminder) ?? .default
    }

    /// Gives "now" for a profile with no birthday. Set it in `JSONDecoder.userInfo` under
    /// `birthdayFallbackKey` when the decoding runs outside the dependency scope that holds the date.
    struct BirthdayFallback: Sendable {
        let now: @Sendable () -> Date
        init(_ now: @escaping @Sendable () -> Date) {
            self.now = now
        }
    }

    static let birthdayFallbackKey: CodingUserInfoKey = {
        guard let key = CodingUserInfoKey(rawValue: "glisten.legacyBirthdayFallback") else {
            preconditionFailure("A non-empty raw value always makes a key.")
        }
        return key
    }()

    private enum CodingKeys: String, CodingKey {
        case id, name, birthday, avatarImageData, selectedAlbumIdentifier
        case imageRevealStyle, tintColor, brushingEvents, brushingReminder
    }
}

/// One brushing event in the legacy JSON. Frozen for the same reason as `LegacyProfile`.
struct LegacyBrushingEvent: Codable {
    let id: UUID
    var timestamp: Date
    var photoLocalIdentifier: String?
}

/// The reminder settings in the legacy JSON. Frozen for the same reason as `LegacyProfile`.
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
