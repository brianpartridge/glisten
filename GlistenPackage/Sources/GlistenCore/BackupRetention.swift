//
//  BackupRetention.swift
//  Glisten
//

import Foundation
import SQLiteData

/// Safety backups, automatic backups, their names, and the prune. Each function takes the
/// file system, so the name and prune rules can be tested with `FakeFileSystem`.
extension BackupPackage {
    // MARK: Names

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
        keep: Int? = safetyBackupLimit,
        fileSystem: any FileSystem
    ) throws -> URL {
        try writeSafetyBackup(in: directory, now: now, prefix: prefix, keep: keep, fileSystem: fileSystem) { candidate in
            try write(
                from: database, to: candidate, now: now, appVersion: appVersion, appBuild: appBuild, fileSystem: fileSystem
            )
        }
    }

    /// Writes a safety backup of the main database of `db` into `directory`, with the same
    /// names and pruning as `writeSafetyBackup(of:in:now:appVersion:appBuild:prefix:keep:fileSystem:)`.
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
        keep: Int? = safetyBackupLimit,
        fileSystem: any FileSystem
    ) throws -> URL {
        try writeSafetyBackup(in: directory, now: now, prefix: prefix, keep: keep, fileSystem: fileSystem) { candidate in
            try write(from: db, to: candidate, now: now, appVersion: appVersion, appBuild: appBuild, fileSystem: fileSystem)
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
        fileSystem: any FileSystem,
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
                    appBuild: appBuild,
                    fileSystem: fileSystem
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

    /// Gives `writePackage` a new name in `directory`, then prunes. `writePackage` writes the
    /// package at the URL that it gets and returns it. Tests give a writer of fake packages.
    static func writeSafetyBackup(
        in directory: URL,
        now: Date,
        prefix: String,
        keep: Int?,
        fileSystem: any FileSystem,
        writePackage: (URL) throws -> URL
    ) throws -> URL {
        let packageURL: URL
        do {
            try fileSystem.createDirectory(at: directory, withIntermediateDirectories: true)
            // Two imports in one millisecond would have the same name. Move the time forward,
            // so the names stay in time order.
            var date = now
            var candidate = directory.appending(path: safetyBackupFilename(for: date, prefix: prefix))
            while fileSystem.fileExists(at: candidate) {
                date = date.addingTimeInterval(0.001)
                candidate = directory.appending(path: safetyBackupFilename(for: date, prefix: prefix))
            }
            packageURL = try writePackage(candidate)
        } catch {
            throw BackupPackageError.safetyBackupFailed(error.localizedDescription)
        }
        if let keep {
            try? pruneSafetyBackups(in: directory, keep: keep, prefix: prefix, keeping: packageURL, fileSystem: fileSystem)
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
        keeping newest: URL? = nil,
        fileSystem: any FileSystem
    ) throws {
        let keptName = newest?.lastPathComponent
        let others = try backupNames(in: directory, prefix: prefix, fileSystem: fileSystem).filter { $0 != keptName }
        var complete: [String] = []
        for name in others {
            if isComplete(directory.appending(path: name), fileSystem: fileSystem) {
                complete.append(name)
            } else {
                try fileSystem.removeItem(at: directory.appending(path: name))
            }
        }
        let othersToKeep = max(0, keep - (keptName == nil ? 0 : 1))
        for name in complete.dropFirst(othersToKeep) {
            try fileSystem.removeItem(at: directory.appending(path: name))
        }
    }

    /// The names of the backups with `prefix` in `directory`, newest first. An empty list when
    /// the folder does not exist.
    static func backupNames(in directory: URL, prefix: String, fileSystem: any FileSystem) throws -> [String] {
        guard fileSystem.fileExists(at: directory) else { return [] }
        return try fileSystem.contentsOfDirectory(at: directory)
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
    static func isAutomaticBackupDue(in directory: URL, now: Date, fileSystem: any FileSystem) -> Bool {
        let names = (try? backupNames(in: directory, prefix: automaticBackupPrefix, fileSystem: fileSystem)) ?? []
        let newest = names
            .compactMap { name in
                backupDate(fromFilename: name, prefix: automaticBackupPrefix).map { (name: name, date: $0) }
            }
            .filter { $0.date <= now }
            .sorted { $0.date > $1.date }
            .first { isComplete(directory.appending(path: $0.name), fileSystem: fileSystem) }
        guard let newest else { return true }
        return now.timeIntervalSince(newest.date) >= automaticBackupInterval
    }

    /// True when the package has a valid manifest and its database file.
    static func isComplete(_ packageURL: URL, fileSystem: any FileSystem) -> Bool {
        guard (try? readManifest(in: packageURL, fileSystem: fileSystem)) != nil else { return false }
        return fileSystem.fileExists(at: packageURL.appending(path: databaseFilename))
    }
}
