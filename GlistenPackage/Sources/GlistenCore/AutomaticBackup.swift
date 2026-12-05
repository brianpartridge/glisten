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
        guard BackupPackage.isAutomaticBackupDue(in: directory, now: now) else { return nil }
        let backup = try BackupPackage.writeSafetyBackup(
            of: database,
            in: directory,
            now: now,
            appVersion: appVersion,
            appBuild: appBuild,
            prefix: BackupPackage.automaticBackupPrefix,
            keep: nil
        )
        let manifest: BackupManifest
        do {
            manifest = try BackupPackage.readManifest(in: backup)
        } catch {
            // A backup that cannot be read must not push out good ones.
            try? FileManager.default.removeItem(at: backup)
            throw error
        }
        guard manifest.profileCount > 0 else {
            try FileManager.default.removeItem(at: backup)
            return nil
        }
        try? BackupPackage.pruneSafetyBackups(
            in: directory,
            keep: BackupPackage.automaticBackupLimit,
            prefix: BackupPackage.automaticBackupPrefix,
            keeping: backup
        )
        return backup
    }

    /// `writeIfDue(of:in:now:appVersion:appBuild:)` for `@Dependency(\.defaultDatabase)`.
    /// The app target uses it, because it does not import SQLiteData.
    @MainActor
    @discardableResult
    public static func writeIfDue(
        in directory: URL,
        now: Date,
        appVersion: String,
        appBuild: String
    ) throws -> URL? {
        @Dependency(\.defaultDatabase) var database
        return try writeIfDue(of: database, in: directory, now: now, appVersion: appVersion, appBuild: appBuild)
    }
}
