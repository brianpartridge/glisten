//
//  DataTransfer.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

/// Export, import, and backup packages of all data. Each function takes the database that it
/// reads or writes. Each file operation goes through `@Dependency(\.fileSystem)`, which each
/// function reads before it opens a transaction.
public enum DataTransfer {
    /// The result of an import.
    public struct ImportResult: Equatable, Sendable {
        /// The backup of the data from before the import.
        public var safetyBackup: URL
        /// The number of profiles in the file. The import makes the database hold exactly the
        /// rows of the file, so this is also the number of profiles in the database after it.
        public var profileCount: Int

        public init(safetyBackup: URL, profileCount: Int) {
            self.safetyBackup = safetyBackup
            self.profileCount = profileCount
        }
    }

    // MARK: - JSON Export

    /// Exports all profiles, events, and token ledger entries in export format version 2.
    ///
    /// The reads run in one transaction, so the file is a consistent snapshot. A read error is
    /// thrown, so a failed read never gives a file with missing data.
    public static func exportData(from database: any DatabaseReader) throws -> Data {
        let file = try database.read { db in
            try ExportV2.File.snapshot(db)
        }
        return try ExportV2.encoder().encode(file)
    }

    /// The number of profiles in an export file of any supported format. Throws if the file
    /// is not a valid export.
    public static func exportProfileCount(in data: Data) throws -> Int {
        try ExportFile.decode(data).profileCount
    }

    /// Replaces all profiles, events, and token ledger entries with the contents of the file.
    ///
    /// Reads export format version 2 and the legacy format (a bare array of profiles). The
    /// file is decoded before the write, and the write is one transaction, so an error leaves
    /// the database unchanged. The transaction first writes a safety backup of the current
    /// data into `safetyBackupDirectory`, then the restore. So no sync write can commit between
    /// the backup and the restore, and the sync engine can keep running: the restore changes
    /// go to iCloud through the normal path. If that backup fails, nothing changes. If the
    /// restore fails, the backup file stays.
    @discardableResult
    public static func importExport(
        _ data: Data,
        into database: any DatabaseWriter,
        safetyBackupDirectory: URL,
        now: Date,
        appVersion: String,
        appBuild: String
    ) throws -> ImportResult {
        @Dependency(\.fileSystem) var fileSystem
        let file = try ExportFile.decode(data)
        if case .v2(let v2) = file {
            try ExportV2.validateLedger(v2)
        }
        let safetyBackup = try BackupPackage.restoreWithSafetyBackup(
            of: database,
            in: safetyBackupDirectory,
            now: now,
            appVersion: appVersion,
            appBuild: appBuild,
            fileSystem: fileSystem
        ) { db in
            try file.replaceAll(in: db)
        }
        return ImportResult(safetyBackup: safetyBackup, profileCount: file.profileCount)
    }

    // MARK: - Backup Packages

    /// Writes a backup package of all data to `packageURL`. The package must not exist.
    /// - Returns: `packageURL`.
    @discardableResult
    public static func writeBackup(
        of database: any DatabaseWriter,
        to packageURL: URL,
        now: Date,
        appVersion: String,
        appBuild: String
    ) throws -> URL {
        @Dependency(\.fileSystem) var fileSystem
        return try BackupPackage.write(
            from: database,
            to: packageURL,
            now: now,
            appVersion: appVersion,
            appBuild: appBuild,
            fileSystem: fileSystem
        )
    }

    /// Checks a backup package and gives the facts that the import confirmation shows.
    /// The package is not changed. Temporary files go into `workDir` and are removed.
    public static func inspectBackup(at packageURL: URL, workDir: URL) throws -> BackupSummary {
        @Dependency(\.fileSystem) var fileSystem
        return try BackupPackage.stage(packageURL, in: workDir, fileSystem: fileSystem).summary
    }

    /// Replaces all profiles, events, and token ledger entries with the contents of a backup
    /// package.
    ///
    /// The package is checked and read before any change. Then one write transaction first
    /// writes a safety backup of the current data into `safetyBackupDirectory`, then the
    /// replacement. So no sync write can commit between the backup and the restore, and the
    /// sync engine can keep running. If that backup fails, nothing changes. An error rolls the
    /// transaction back and leaves the database unchanged. The backup file then stays.
    ///
    /// With `forceAllRows`, the restore also writes each row that is equal to its live row, so
    /// each row uploads to iCloud again and wins over older changes from other devices. See
    /// `BackupPackage.replaceAll(with:forceAllRows:in:)`.
    @discardableResult
    public static func importBackup(
        at packageURL: URL,
        into database: any DatabaseWriter,
        workDir: URL,
        safetyBackupDirectory: URL,
        now: Date,
        appVersion: String,
        appBuild: String,
        forceAllRows: Bool = false
    ) throws -> ImportResult {
        @Dependency(\.fileSystem) var fileSystem
        let staged = try BackupPackage.stage(packageURL, in: workDir, fileSystem: fileSystem)
        let safetyBackup = try BackupPackage.restoreWithSafetyBackup(
            of: database,
            in: safetyBackupDirectory,
            now: now,
            appVersion: appVersion,
            appBuild: appBuild,
            fileSystem: fileSystem
        ) { db in
            try BackupPackage.replaceAll(with: staged, forceAllRows: forceAllRows, in: db)
        }
        return ImportResult(safetyBackup: safetyBackup, profileCount: staged.summary.profileCount)
    }
}
