//
//  BackupPackage.swift
//  Glisten
//

import CryptoKit
import Dependencies
import Foundation
import SQLiteData
import UniformTypeIdentifiers

// Too long. A later PR splits it. AGENTS.md "Lint" lists each such file.
// swiftlint:disable file_length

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
/// a package with no manifest is not complete.
public enum BackupPackage { // swiftlint:disable:this type_body_length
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

    /// For example `Glisten-Pre-Import-2026-11-10T10-40-00.000Z.glistenbackup`. The time is in
    /// UTC with milliseconds, so the names sort in time order.
    static func safetyBackupFilename(for date: Date, prefix: String = safetyBackupPrefix) -> String {
        let stamp = ExportV2.dateString(from: date).replacingOccurrences(of: ":", with: "-")
        return "\(prefix)\(stamp).\(pathExtension)"
    }

    /// The time in a name from `safetyBackupFilename(for:prefix:)`, or nil for another name.
    static func backupDate(fromFilename name: String, prefix: String) -> Date? {
        let suffix = ".\(pathExtension)"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        let stamp = name.dropFirst(prefix.count).dropLast(suffix.count)
        guard let separator = stamp.firstIndex(of: "T") else { return nil }
        let day = stamp[..<separator]
        let time = stamp[separator...].replacingOccurrences(of: "-", with: ":")
        return ExportV2.date(from: day + time)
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
        appBuild: String
    ) throws -> URL {
        try write(to: packageURL, now: now, appVersion: appVersion, appBuild: appBuild) { databaseURL in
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
        appBuild: String
    ) throws -> URL {
        try write(to: packageURL, now: now, appVersion: appVersion, appBuild: appBuild) { databaseURL in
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
            let fileManager = FileManager.default
            for suffix in ["-wal", "-shm"] {
                let url = URL(filePath: databaseURL.path + suffix)
                if fileManager.fileExists(atPath: url.path) {
                    try fileManager.removeItem(at: url)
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
        copyDatabase: (URL) throws -> Void
    ) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: packageURL, withIntermediateDirectories: false)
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
                databaseSHA256: try sha256(of: databaseURL)
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(manifest)
                .write(to: packageURL.appending(path: manifestFilename), options: .atomic)
            return packageURL
        } catch {
            try? fileManager.removeItem(at: packageURL)
            throw error
        }
    }

    // MARK: Stage

    /// Checks a backup package and reads its rows. The package itself is never changed.
    ///
    /// The database is copied into a new folder in `workDir`, checked, migrated to the current
    /// schema, and read. The copy is removed before this function returns. Never open the copy
    /// with a `SyncEngine`.
    static func stage(_ packageURL: URL, in workDir: URL) throws -> StagedBackup { // swiftlint:disable:this function_body_length
        let manifest = try readManifest(in: packageURL)

        let fileManager = FileManager.default
        let stagingDir = workDir.appending(path: "Staged-\(UUID().uuidString)")
        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingDir) }

        let sourceURL = packageURL.appending(path: databaseFilename)
        let stagedURL = stagingDir.appending(path: databaseFilename)
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw BackupPackageError.damaged("It has no database.")
        }
        // `copyItem` keeps a symbolic link. A linked database would let the checks and the
        // migration below change the file that the link points to. Accept only a regular file.
        let sourceValues = try sourceURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        guard sourceValues.isSymbolicLink != true, sourceValues.isRegularFile == true else {
            throw BackupPackageError.damaged("Its database is not a regular file.")
        }
        try fileManager.copyItem(at: sourceURL, to: stagedURL)
        guard try sha256(of: stagedURL) == manifest.databaseSHA256.lowercased() else {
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
    static func readManifest(in packageURL: URL) throws -> BackupManifest {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: packageURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            throw BackupPackageError.notABackup
        }
        guard let data = try? Data(contentsOf: packageURL.appending(path: manifestFilename)) else {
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
            // For example, an enum value that this version does not know, or a repeated album selection id.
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

    static func sha256(of url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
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
    static func replaceAll(with staged: StagedBackup, in db: Database) throws {
        let liveProfiles = Dictionary(uniqueKeysWithValues: try Profile.fetchAll(db).map { ($0.id, $0) })
        let liveEvents = Dictionary(uniqueKeysWithValues: try BrushingEvent.fetchAll(db).map { ($0.id, $0) })
        let liveEntries = Dictionary(uniqueKeysWithValues: try TokenLedgerEntry.fetchAll(db).map { ($0.id, $0) })

        // Compare before `storedDate`: the comparison rounds each date to its millisecond.
        for var profile in staged.profiles {
            if let live = liveProfiles[profile.id], RestoreComparison.isEqual(live, profile) { continue }
            profile.birthday = ExportV2.storedDate(profile.birthday)
            profile.celebratedStreakStart = profile.celebratedStreakStart.map(ExportV2.storedDate)
            try Profile.upsert { profile }.execute(db)
        }
        try RestoreComparison.restoreAlbumSelections(staged.albumSelections, in: db)
        // Write all events before the ledger, because a ledger entry can link to an event.
        for var event in staged.events {
            if let live = liveEvents[event.id], RestoreComparison.isEqual(live, event) { continue }
            event.timestamp = ExportV2.storedDate(event.timestamp)
            try BrushingEvent.upsert { event }.execute(db)
        }
        for var entry in staged.entries {
            if let live = liveEntries[entry.id], RestoreComparison.isEqual(live, entry) { continue }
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

    // MARK: Safety backups

    /// Writes a safety backup of `database` into `directory`, then keeps only the newest
    /// `keep` backups with the same prefix. A `keep` of nil prunes nothing.
    ///
    /// Throws `safetyBackupFailed` if the backup cannot be written. Then the caller must not
    /// change the database.
    static func writeSafetyBackup(
        of database: any DatabaseWriter,
        in directory: URL,
        now: Date,
        appVersion: String,
        appBuild: String,
        prefix: String = safetyBackupPrefix,
        keep: Int? = safetyBackupLimit
    ) throws -> URL {
        try writeSafetyBackup(in: directory, now: now, prefix: prefix, keep: keep) { candidate in
            try write(from: database, to: candidate, now: now, appVersion: appVersion, appBuild: appBuild)
        }
    }

    /// Writes a safety backup of the main database of `db` into `directory`, with the same
    /// names and pruning as `writeSafetyBackup(of:in:now:appVersion:appBuild:prefix:keep:)`.
    ///
    /// Call it inside the restore transaction, before the restore writes. Then no other write
    /// can commit between the backup and the restore. If the restore throws, the transaction
    /// rolls back and the backup file stays.
    static func writeSafetyBackup(
        of db: Database,
        in directory: URL,
        now: Date,
        appVersion: String,
        appBuild: String,
        prefix: String = safetyBackupPrefix,
        keep: Int? = safetyBackupLimit
    ) throws -> URL {
        try writeSafetyBackup(in: directory, now: now, prefix: prefix, keep: keep) { candidate in
            try write(from: db, to: candidate, now: now, appVersion: appVersion, appBuild: appBuild)
        }
    }

    /// Writes a safety backup of the committed data into `directory`, then runs `restore`,
    /// both in one write transaction on the writer connection. Returns the backup URL.
    ///
    /// The transaction is `DEFERRED`. GRDB starts a plain `write` with `BEGIN IMMEDIATE`, and
    /// the SQLite backup API returns `SQLITE_BUSY` while its source is in a write transaction.
    /// A deferred transaction takes no write lock until its first write, so the backup can run
    /// first. GRDB runs all writes on this one connection, one at a time, so no other write
    /// can commit between the backup and the restore. A backup after the first write of the
    /// transaction fails, so the backup can never hold restored rows.
    ///
    /// If the backup fails, nothing changes. If `restore` throws, the transaction rolls back
    /// and the backup file stays.
    static func restoreWithSafetyBackup(
        of database: any DatabaseWriter,
        in directory: URL,
        now: Date,
        appVersion: String,
        appBuild: String,
        restore: (Database) throws -> Void
    ) throws -> URL {
        // GRDB calls: `write` begins `IMMEDIATE`, and SQLiteData has no deferred
        // transaction. See the reason above.
        try database.writeWithoutTransaction { db in
            var safetyBackup: URL?
            try db.inTransaction(.deferred) {
                safetyBackup = try writeSafetyBackup(
                    of: db,
                    in: directory,
                    now: now,
                    appVersion: appVersion,
                    appBuild: appBuild
                )
                try restore(db)
                return .commit
            }
            guard let safetyBackup else {
                throw BackupPackageError.safetyBackupFailed("The restore did not run.")
            }
            return safetyBackup
        }
    }

    private static func writeSafetyBackup(
        in directory: URL,
        now: Date,
        prefix: String,
        keep: Int?,
        writePackage: (URL) throws -> URL
    ) throws -> URL {
        let fileManager = FileManager.default
        let packageURL: URL
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            // Two imports in one millisecond would have the same name. Move the time forward,
            // so the names stay in time order.
            var date = now
            var candidate = directory.appending(path: safetyBackupFilename(for: date, prefix: prefix))
            while fileManager.fileExists(atPath: candidate.path) {
                date = date.addingTimeInterval(0.001)
                candidate = directory.appending(path: safetyBackupFilename(for: date, prefix: prefix))
            }
            packageURL = try writePackage(candidate)
        } catch {
            throw BackupPackageError.safetyBackupFailed(error.localizedDescription)
        }
        if let keep {
            try? pruneSafetyBackups(in: directory, keep: keep, prefix: prefix, keeping: packageURL)
        }
        return packageURL
    }

    /// Removes the oldest backups with `prefix` in `directory`, so only `keep` stay. Other
    /// files are not touched.
    ///
    /// `newest` is never removed, and it uses one of the `keep` places. A clock that moved back
    /// gives the new backup an older name, and a sort by name alone would remove it.
    ///
    /// Only complete packages use the `keep` places. An incomplete package, from an
    /// interrupted write, is not counted, so it cannot push a complete backup out. It is
    /// removed, because it cannot be restored.
    static func pruneSafetyBackups(
        in directory: URL,
        keep: Int,
        prefix: String = safetyBackupPrefix,
        keeping newest: URL? = nil
    ) throws {
        let fileManager = FileManager.default
        let keptName = newest?.lastPathComponent
        let others = try backupNames(in: directory, prefix: prefix).filter { $0 != keptName }
        var complete: [String] = []
        for name in others {
            if isComplete(directory.appending(path: name)) {
                complete.append(name)
            } else {
                try fileManager.removeItem(at: directory.appending(path: name))
            }
        }
        let othersToKeep = max(0, keep - (keptName == nil ? 0 : 1))
        for name in complete.dropFirst(othersToKeep) {
            try fileManager.removeItem(at: directory.appending(path: name))
        }
    }

    /// The names of the backups with `prefix` in `directory`, newest first. An empty list when
    /// the folder does not exist.
    static func backupNames(in directory: URL, prefix: String) throws -> [String] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        return try fileManager.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix(prefix) && $0.hasSuffix(".\(pathExtension)") }
            .sorted(by: >)
    }

    // MARK: Automatic backups

    /// True when `directory` has no automatic backup that is newer than
    /// `automaticBackupInterval` before `now`.
    ///
    /// Only a complete package counts: it has a valid manifest and a database file. A package
    /// that an interrupted write left has no manifest. A name with a time after `now` does not
    /// count either, so a wrong clock cannot stop the backups for days.
    static func isAutomaticBackupDue(in directory: URL, now: Date) -> Bool {
        let names = (try? backupNames(in: directory, prefix: automaticBackupPrefix)) ?? []
        let newest = names
            .compactMap { name in
                backupDate(fromFilename: name, prefix: automaticBackupPrefix).map { (name: name, date: $0) }
            }
            .filter { $0.date <= now }
            .sorted { $0.date > $1.date }
            .first { isComplete(directory.appending(path: $0.name)) }
        guard let newest else { return true }
        return now.timeIntervalSince(newest.date) >= automaticBackupInterval
    }

    /// True when the package has a valid manifest and its database file.
    static func isComplete(_ packageURL: URL) -> Bool {
        guard (try? readManifest(in: packageURL)) != nil else { return false }
        return FileManager.default.fileExists(atPath: packageURL.appending(path: databaseFilename).path)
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
