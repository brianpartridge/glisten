//
//  BackupPackage.swift
//  Glisten
//

import CryptoKit
import Dependencies
import Foundation
import SQLiteData
import UniformTypeIdentifiers

// MARK: - File type

extension UTType {
    /// A Glisten backup: a package folder with the extension `glistenbackup`.
    ///
    /// The app's Info.plist exports this type. It conforms to `com.apple.package` and
    /// `public.composite-content`, so the Files app shows the folder as one file.
    public static let glistenBackup = UTType(
        exportedAs: "net.brianpartridge.glisten.backup",
        conformingTo: .package
    )
}

// MARK: - Manifest

/// The `manifest.json` file of a backup package. Format version 1 is frozen: do not change
/// these fields or their coding keys. For a new field, add a new format version.
///
/// The stage of an import reads the manifest to check the hash, the counts, and the
/// migrations. Packages that earlier app versions wrote, for example the automatic and the
/// account change backups, must still restore. A changed field or key makes such a package
/// fail the checks.
public struct BackupManifest: Codable, Equatable, Sendable {
    /// The package format version. See `BackupPackage.formatVersion`.
    public var formatVersion: Int
    /// The time of the backup, as an ISO 8601 string with milliseconds in UTC.
    public var createdAt: String
    public var appVersion: String
    public var appBuild: String
    /// The identifiers of the migrations that the database has, in the order that they ran.
    public var migrations: [String]
    public var profileCount: Int
    public var brushingEventCount: Int
    public var tokenLedgerEntryCount: Int
    /// Always `Glisten.sqlite`.
    public var databaseFilename: String
    /// The SHA-256 hash of the database file, as lowercase hexadecimal.
    public var databaseSHA256: String

    /// The parsed `createdAt` value, or nil if the string is not valid.
    public var createdDate: Date? {
        ExportV2.date(from: createdAt)
    }
}

/// The facts that the import confirmation shows about a backup.
public struct BackupSummary: Equatable, Sendable {
    public var profileCount: Int
    public var createdAt: Date?
    public var appVersion: String

    public init(profileCount: Int, createdAt: Date?, appVersion: String) {
        self.profileCount = profileCount
        self.createdAt = createdAt
        self.appVersion = appVersion
    }
}

// MARK: - Errors

/// Why a backup cannot be read or restored. The messages are for a parent, not a developer.
public enum BackupPackageError: Error, LocalizedError, Equatable {
    case notABackup
    case unsupportedFormatVersion(Int)
    case newerSchema([String])
    case divergentHistory
    case checksumMismatch
    case damaged(String)
    case countMismatch
    case safetyBackupFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notABackup:
            "This file is not a Glisten backup."
        case .unsupportedFormatVersion(let version):
            "This backup uses a newer format (version \(version)). Update Glisten, then try again."
        case .newerSchema:
            "This backup was made by a newer version of Glisten. Update Glisten, then try again."
        case .divergentHistory:
            "This backup was made by a different version of Glisten that this version cannot read."
        case .checksumMismatch:
            "This backup is damaged. Its data changed after it was made."
        case .damaged(let reason):
            "This backup is damaged. \(reason)"
        case .countMismatch:
            "This backup is damaged. Some of its data is missing."
        case .safetyBackupFailed(let reason):
            "Glisten could not save a copy of the current data, so nothing changed. \(reason)"
        }
    }
}

// MARK: - Package

/// Reads and writes Glisten backup packages.
///
/// A package is a folder that holds `Glisten.sqlite`, a copy of the main database, and
/// `manifest.json`. A backup of a database writer uses `VACUUM INTO`. A safety backup inside
/// a restore transaction uses the SQLite online backup API. The manifest is written last, so
/// a package with no manifest is not complete. `BackupRetention.swift` holds the safety
/// backups, the automatic backups, and the prune.
public enum BackupPackage {
    public static let formatVersion = 1
    public static let pathExtension = "glistenbackup"
    public static let databaseFilename = "Glisten.sqlite"
    public static let manifestFilename = "manifest.json"
    /// The name prefix of each safety backup. Only files with this prefix are pruned.
    public static let safetyBackupPrefix = "Glisten-Pre-Import-"
    /// The number of safety backups to keep.
    public static let safetyBackupLimit = 5
    /// The name prefix of each backup that an iCloud account change writes. These are never
    /// pruned.
    public static let accountChangeBackupPrefix = "Glisten-Account-Change-"
    /// The name prefix of each daily automatic backup.
    public static let automaticBackupPrefix = "Glisten-Automatic-"
    /// The number of automatic backups to keep.
    public static let automaticBackupLimit = 7
    /// The time between two automatic backups.
    public static let automaticBackupInterval: TimeInterval = 24 * 60 * 60

    /// The rows of a staged backup, read from a copy that was migrated to the current schema.
    struct StagedBackup: Equatable {
        var manifest: BackupManifest
        var profiles: [Profile]
        var events: [BrushingEvent]
        var entries: [TokenLedgerEntry]
        var albumSelections: [ProfileAlbumSelection] = []

        var summary: BackupSummary {
            BackupSummary(
                profileCount: profiles.count,
                createdAt: manifest.createdDate,
                appVersion: manifest.appVersion
            )
        }
    }

    /// For example `Glisten-2026-11-10.glistenbackup`, with the day in the calendar's time zone.
    public static func filename(for date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        return "Glisten-\(formatter.string(from: date)).\(pathExtension)"
    }

    // MARK: Write

    /// Writes a backup of `database` to a new package at `packageURL`, with `VACUUM INTO`.
    ///
    /// The package must not exist. If a step fails, the partial package is removed.
    /// - Returns: `packageURL`.
    @discardableResult
    static func write(
        from database: any DatabaseWriter,
        to packageURL: URL,
        now: Date,
        appVersion: String,
        appBuild: String,
        fileSystem: any FileSystem
    ) throws -> URL {
        try write(to: packageURL, now: now, appVersion: appVersion, appBuild: appBuild, fileSystem: fileSystem) { databaseURL in
            // GRDB call: SQLiteData and StructuredQueries have no `VACUUM INTO`.
            try database.vacuum(into: databaseURL.path)
        }
    }

    /// Writes a backup of the main database of `db` to a new package at `packageURL`, with the
    /// SQLite online backup API.
    ///
    /// Call it inside a `DEFERRED` write transaction, before the transaction writes. See
    /// `restoreWithSafetyBackup`. `VACUUM INTO` cannot run inside a transaction. The backup
    /// reads the pages through `db`, so it copies the view of this connection. Before the
    /// first write of the transaction, that view is the committed state. After a write, SQLite
    /// refuses the copy with `SQLITE_BUSY`.
    ///
    /// Only the main database is copied. The attached metadatabase and the temporary sync
    /// triggers are not in the copy.
    @discardableResult
    static func write(
        from db: Database,
        to packageURL: URL,
        now: Date,
        appVersion: String,
        appBuild: String,
        fileSystem: any FileSystem
    ) throws -> URL {
        try write(to: packageURL, now: now, appVersion: appVersion, appBuild: appBuild, fileSystem: fileSystem) { databaseURL in
            let copy = try DatabaseQueue(path: databaseURL.path)
            do {
                // GRDB calls: SQLiteData has no online backup API. The backup must run
                // outside a transaction on the copy.
                try copy.writeWithoutTransaction { copyDb in
                    try db.backup(to: copyDb)
                    // A page copy of a WAL database keeps the WAL mark in the file header.
                    // Use a rollback journal, so the package holds only one database file.
                    try #sql("PRAGMA journal_mode = DELETE").execute(copyDb)
                }
                try copy.close()
            } catch {
                try? copy.close()
                throw error
            }
            // The switch to the rollback journal checkpoints the WAL file and deletes it, but
            // SQLite can leave the shared memory file. No connection is open, so remove both.
            for suffix in ["-wal", "-shm"] {
                let url = URL(filePath: databaseURL.path + suffix)
                if fileSystem.fileExists(at: url) {
                    try fileSystem.removeItem(at: url)
                }
            }
        }
    }

    /// Makes the package folder, lets `copyDatabase` write the database file, then writes the
    /// manifest. If a step fails, the partial package is removed.
    private static func write(
        to packageURL: URL,
        now: Date,
        appVersion: String,
        appBuild: String,
        fileSystem: any FileSystem,
        copyDatabase: (URL) throws -> Void
    ) throws -> URL {
        try fileSystem.createDirectory(at: packageURL, withIntermediateDirectories: false)
        do {
            let databaseURL = packageURL.appending(path: databaseFilename)
            try copyDatabase(databaseURL)

            // Read the facts from the copy, not from the live database, so they match the file.
            var configuration = Configuration()
            configuration.readonly = true
            let copy = try DatabaseQueue(path: databaseURL.path, configuration: configuration)
            let facts = try copy.read { db in
                (
                    migrations: try GlistenSchema.appliedMigrations(db),
                    profiles: try Profile.fetchCount(db),
                    events: try BrushingEvent.fetchCount(db),
                    entries: try TokenLedgerEntry.fetchCount(db)
                )
            }
            try copy.close()

            let manifest = BackupManifest(
                formatVersion: formatVersion,
                createdAt: ExportV2.dateString(from: now),
                appVersion: appVersion,
                appBuild: appBuild,
                migrations: facts.migrations,
                profileCount: facts.profiles,
                brushingEventCount: facts.events,
                tokenLedgerEntryCount: facts.entries,
                databaseFilename: databaseFilename,
                databaseSHA256: try sha256(of: databaseURL, fileSystem: fileSystem)
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try fileSystem.write(encoder.encode(manifest), to: packageURL.appending(path: manifestFilename))
            return packageURL
        } catch {
            try? fileSystem.removeItem(at: packageURL)
            throw error
        }
    }

    // MARK: Stage

    /// Checks a backup package and reads its rows. The package itself is never changed.
    ///
    /// The database is copied into a new folder in `workDir`, checked, migrated to the current
    /// schema, and read. The copy is removed before this function returns. Never open the copy
    /// with a `SyncEngine`.
    static func stage( // swiftlint:disable:this function_body_length
        _ packageURL: URL,
        in workDir: URL,
        fileSystem: any FileSystem
    ) throws -> StagedBackup {
        let manifest = try readManifest(in: packageURL, fileSystem: fileSystem)

        let stagingDir = workDir.appending(path: "Staged-\(UUID().uuidString)")
        try fileSystem.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fileSystem.removeItem(at: stagingDir) }

        let sourceURL = packageURL.appending(path: databaseFilename)
        let stagedURL = stagingDir.appending(path: databaseFilename)
        guard fileSystem.fileExists(at: sourceURL) else {
            throw BackupPackageError.damaged("It has no database.")
        }
        // `copyItem` keeps a symbolic link. A linked database would let the checks and the
        // migration below change the file that the link points to. Accept only a regular file.
        guard try fileSystem.isRegularFile(at: sourceURL) else {
            throw BackupPackageError.damaged("Its database is not a regular file.")
        }
        try fileSystem.copyItem(at: sourceURL, to: stagedURL)
        guard try sha256(of: stagedURL, fileSystem: fileSystem) == manifest.databaseSHA256.lowercased() else {
            throw BackupPackageError.checksumMismatch
        }

        // GRDB call: a plain queue, not `SQLiteData.defaultDatabase`. The staged copy must not get
        // the live configuration, the metadatabase, or a sync engine.
        let queue: DatabaseQueue
        do {
            queue = try DatabaseQueue(path: stagedURL.path)
        } catch {
            throw BackupPackageError.damaged("Its database cannot be opened.")
        }
        defer { try? queue.close() }

        try checkIntegrity(of: queue)
        try checkHistory(of: queue, manifest: manifest)

        do {
            try stagingMigrator().migrate(queue)
        } catch {
            throw BackupPackageError.damaged("Its data cannot be updated to this version of Glisten.")
        }

        let staged = try readRows(of: queue, manifest: manifest)
        guard staged.profiles.count == manifest.profileCount,
              staged.events.count == manifest.brushingEventCount,
              staged.entries.count == manifest.tokenLedgerEntryCount
        else {
            throw BackupPackageError.countMismatch
        }
        // SQLite keeps TEXT ids that differ only in letter case as two rows, but they decode
        // to one UUID. The upserts of the restore would then merge those rows.
        do {
            try ExportFile.validateUniqueIDs(
                profileIDs: staged.profiles.map(\.id),
                eventIDs: staged.events.map(\.id),
                entryIDs: staged.entries.map(\.id)
            )
        } catch {
            throw BackupPackageError.damaged(error.localizedDescription)
        }
        do {
            for (profileID, entries) in Dictionary(grouping: staged.entries, by: \.profileID) {
                try ExportV2.validateLedger(profileID: profileID, amounts: entries.map(\.amount))
            }
        } catch {
            throw BackupPackageError.damaged(error.localizedDescription)
        }
        return staged
    }

    /// Decodes the manifest. A newer format version is reported before other fields are read.
    static func readManifest(in packageURL: URL, fileSystem: any FileSystem) throws -> BackupManifest {
        guard fileSystem.directoryExists(at: packageURL) else {
            throw BackupPackageError.notABackup
        }
        guard let data = try? fileSystem.contents(of: packageURL.appending(path: manifestFilename)) else {
            throw BackupPackageError.notABackup
        }
        guard let header = try? JSONDecoder().decode(VersionHeader.self, from: data) else {
            throw BackupPackageError.notABackup
        }
        guard header.formatVersion == formatVersion else {
            throw BackupPackageError.unsupportedFormatVersion(header.formatVersion)
        }
        guard let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data) else {
            throw BackupPackageError.damaged("Its description file cannot be read.")
        }
        guard manifest.databaseFilename == databaseFilename else {
            throw BackupPackageError.damaged("Its description file cannot be read.")
        }
        return manifest
    }

    private struct VersionHeader: Decodable {
        let formatVersion: Int
    }

    private static func checkIntegrity(of queue: DatabaseQueue) throws {
        let result: [String]
        do {
            result = try queue.read { db in
                try #sql("PRAGMA integrity_check", as: String.self).fetchAll(db)
            }
        } catch {
            throw BackupPackageError.damaged("Its database cannot be read.")
        }
        guard result == ["ok"] else {
            throw BackupPackageError.damaged("Its database has errors.")
        }
    }

    /// The applied migrations must be the first migrations of this app, in order.
    private static func checkHistory(of queue: DatabaseQueue, manifest: BackupManifest) throws {
        let migrator = stagingMigrator()
        let history: (all: Set<String>, applied: [String], completed: [String])
        do {
            history = try queue.read { db in
                (
                    try migrator.appliedIdentifiers(db),
                    try migrator.appliedMigrations(db),
                    try migrator.completedMigrations(db)
                )
            }
        } catch {
            throw BackupPackageError.damaged("Its database cannot be read.")
        }
        let known = Set(migrator.migrations)
        let unknown = history.all.subtracting(known)
        guard unknown.isEmpty else {
            let ordered = manifest.migrations.filter(unknown.contains)
            throw BackupPackageError.newerSchema(ordered.isEmpty ? unknown.sorted() : ordered)
        }
        guard !history.applied.isEmpty else {
            throw BackupPackageError.notABackup
        }
        guard history.applied == history.completed else {
            throw BackupPackageError.divergentHistory
        }
        guard history.applied == manifest.migrations else {
            throw BackupPackageError.damaged("Its description does not match its data.")
        }
    }

    private static func readRows(of queue: DatabaseQueue, manifest: BackupManifest) throws -> StagedBackup {
        let violations: Int
        do {
            violations = try queue.read { db in
                try #sql("SELECT count(*) FROM pragma_foreign_key_check()", as: Int.self).fetchOne(db) ?? 0
            }
        } catch {
            throw BackupPackageError.damaged("Its database cannot be read.")
        }
        guard violations == 0 else {
            throw BackupPackageError.damaged("Some of its data is not linked correctly.")
        }
        do {
            return try queue.read { db in
                StagedBackup(
                    manifest: manifest,
                    profiles: try Profile.order(by: \.id).fetchAll(db),
                    events: try BrushingEvent.order(by: \.id).fetchAll(db),
                    entries: try TokenLedgerEntry.order(by: \.id).fetchAll(db),
                    albumSelections: try RestoreComparison.albumSelections(in: db)
                )
            }
        } catch {
            // For example, a date that cannot be read, or a repeated album selection id. An enum text
            // that this version does not know reads as `.unknown(text)`, so it does not stop the stage.
            throw BackupPackageError.damaged("Some of its data cannot be read by this version of Glisten.")
        }
    }

    /// The migrator for a staged copy. It never erases, and its data migrations read an empty
    /// store, so live defaults never go into a restored file.
    private static func stagingMigrator() -> DatabaseMigrator {
        GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        )
    }

    static func sha256(of url: URL, fileSystem: any FileSystem) throws -> String {
        let data = try fileSystem.contents(of: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Restore

    /// Makes the database hold exactly the staged rows, and writes only the rows that differ.
    ///
    /// Call it inside one write transaction. First it inserts or updates the new and changed
    /// rows: profiles, then album selections, then events, then ledger entries. Then it deletes the live rows that are
    /// not in the backup: ledger entries, then events, then profiles. A row that is equal to
    /// its backup row is not written, so iCloud sync sends only real changes.
    ///
    /// The rows come from a copy that was migrated to the current schema, so a full-row upsert
    /// carries every column, also columns that a later version adds. This is the one place
    /// where a full-row `@Table` upsert is correct.
    ///
    /// With `forceAllRows` ("Force all rows to iCloud" in the debug menu), it also writes each
    /// staged row that is equal to its live row. In SQLiteData 1.13.0 each update of a synced
    /// row gives the row a change time of now and queues it for upload. So the backup wins over
    /// a change that another device made earlier, also one that is on the server and not
    /// fetched yet. The cost: every row uploads again, and an older edit on another device loses.
    static func replaceAll(with staged: StagedBackup, forceAllRows: Bool = false, in db: Database) throws {
        let liveProfiles = Dictionary(uniqueKeysWithValues: try Profile.fetchAll(db).map { ($0.id, $0) })
        let liveEvents = Dictionary(uniqueKeysWithValues: try BrushingEvent.fetchAll(db).map { ($0.id, $0) })
        let liveEntries = Dictionary(uniqueKeysWithValues: try TokenLedgerEntry.fetchAll(db).map { ($0.id, $0) })

        // Compare before `storedDate`: the comparison rounds each date to its millisecond.
        for var profile in staged.profiles {
            if !forceAllRows, let live = liveProfiles[profile.id], RestoreComparison.isEqual(live, profile) { continue }
            profile.birthday = ExportV2.storedDate(profile.birthday)
            profile.celebratedStreakStart = profile.celebratedStreakStart.map(ExportV2.storedDate)
            try Profile.upsert { profile }.execute(db)
        }
        try RestoreComparison.restoreAlbumSelections(staged.albumSelections, forceAllRows: forceAllRows, in: db)
        // Write all events before the ledger, because a ledger entry can link to an event.
        for var event in staged.events {
            if !forceAllRows, let live = liveEvents[event.id], RestoreComparison.isEqual(live, event) { continue }
            event.timestamp = ExportV2.storedDate(event.timestamp)
            try BrushingEvent.upsert { event }.execute(db)
        }
        for var entry in staged.entries {
            if !forceAllRows, let live = liveEntries[entry.id], RestoreComparison.isEqual(live, entry) { continue }
            entry.timestamp = ExportV2.storedDate(entry.timestamp)
            try TokenLedgerEntry.upsert { entry }.execute(db)
        }

        try RestoreComparison.deleteRows(
            notIn: (
                profiles: Set(staged.profiles.map(\.id)),
                events: Set(staged.events.map(\.id)),
                entries: Set(staged.entries.map(\.id))
            ),
            live: (
                profiles: Set(liveProfiles.keys),
                events: Set(liveEvents.keys),
                entries: Set(liveEntries.keys)
            ),
            in: db
        )
    }
}

// MARK: - Schema helpers

extension GlistenSchema {
    /// The applied migrations of `db` that this app knows, in the order that they ran.
    static func appliedMigrations(_ db: Database) throws -> [String] {
        try makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        ).appliedMigrations(db)
    }
}
