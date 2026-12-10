//
//  AutomaticBackup.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

/// The daily backup package. It is the safety net if the iCloud data is deleted.
public enum AutomaticBackup {
    /// `Documents/Automatic Backups`. The Files app shows it, so a parent can restore it.
    public static var defaultDirectory: URL {
        URL.documentsDirectory.appending(path: "Automatic Backups", directoryHint: .isDirectory)
    }

    /// Writes an automatic backup into `directory` when the newest one is 24 hours old or
    /// older, then keeps only the newest 7. A database with no profiles gets no automatic
    /// backup, so empty backups never push out good ones.
    ///
    /// A sync delete can commit just before the backup. So the decision uses the profile count
    /// in the manifest of the new backup, not an earlier read. An empty backup is removed, and
    /// the old backups are pruned only after a backup with profiles is kept.
    /// - Returns: The URL of the new backup, or nil when no backup was due or the database
    ///   had no profiles.
    @discardableResult
    public static func writeIfDue(
        of database: any DatabaseWriter,
        in directory: URL,
        now: Date,
        appVersion: String,
        appBuild: String
    ) throws -> URL? {
        @Dependency(\.fileSystem) var fileSystem
        return try writeIfDue(in: directory, now: now, fileSystem: fileSystem) { candidate in
            try BackupPackage.write(
                from: database, to: candidate, now: now, appVersion: appVersion, appBuild: appBuild, fileSystem: fileSystem
            )
        }
    }

    /// The rules of `writeIfDue(of:in:now:appVersion:appBuild:)`. `writePackage` writes the
    /// package at the URL that it gets and returns it. Tests give a writer of fake packages.
    static func writeIfDue(
        in directory: URL,
        now: Date,
        fileSystem: any FileSystem,
        writePackage: (URL) throws -> URL
    ) throws -> URL? {
        guard BackupPackage.isAutomaticBackupDue(in: directory, now: now, fileSystem: fileSystem) else { return nil }
        let backup = try BackupPackage.writeSafetyBackup(
            in: directory,
            now: now,
            prefix: BackupPackage.automaticBackupPrefix,
            keep: nil,
            fileSystem: fileSystem,
            writePackage: writePackage
        )
        let manifest: BackupManifest
        do {
            manifest = try BackupPackage.readManifest(in: backup, fileSystem: fileSystem)
        } catch {
            // A backup that cannot be read must not push out good ones.
            try? fileSystem.removeItem(at: backup)
            throw error
        }
        guard manifest.profileCount > 0 else {
            try fileSystem.removeItem(at: backup)
            return nil
        }
        try? BackupPackage.pruneSafetyBackups(
            in: directory,
            keep: BackupPackage.automaticBackupLimit,
            prefix: BackupPackage.automaticBackupPrefix,
            keeping: backup,
            fileSystem: fileSystem
        )
        return backup
    }
}
