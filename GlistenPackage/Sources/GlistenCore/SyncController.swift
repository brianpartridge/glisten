//
//  SyncController.swift
//  Glisten
//

import CloudKit
import Dependencies
import Foundation
import IssueReporting
import OSLog
import SQLiteData
import Synchronization

/// The iCloud facts that all of Glisten shares.
public enum GlistenSync {
    /// The CloudKit container. The app entitlements list the same identifier.
    public static let containerIdentifier = "iCloud.net.brianpartridge.Glisten"
    /// The tables that sync. A new table goes here and into the backup restore.
    static let tableNames = [Profile.tableName, BrushingEvent.tableName, TokenLedgerEntry.tableName]

    /// The attach result of the live database. `bootstrapDatabase()` writes it, and
    /// `bootstrapGlisten(syncController:)` gives it to `SyncController.start`.
    static let liveMetadatabaseAttachment = MetadatabaseAttachment()

    /// The configuration of the live database. Each connection attaches the CloudKit
    /// metadatabase. A failed attach does not throw: `attachment` records it, and the main
    /// database still opens. Then `SyncController` starts no engine.
    static func databaseConfiguration(
        attachment: MetadatabaseAttachment,
        attach: @escaping @Sendable (Database) throws -> Void = {
            try $0.attachMetadatabase(containerIdentifier: containerIdentifier)
        }
    ) -> Configuration {
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            attachment.attach(to: db, using: attach)
        }
        return configuration
    }
}

/// Records whether the CloudKit metadatabase attached to each connection of a database.
///
/// The metadatabase is a separate file. If it is damaged, the attach fails. That must not stop
/// the main database from opening, because the app data is still good. The first failure is
/// kept, and `SyncController.start` then refuses to make a sync engine.
public final class MetadatabaseAttachment: Sendable {
    private let failure = Mutex<String?>(nil)

    public init() {}

    /// The first attach error, or nil when each attach succeeded.
    public var error: String? {
        failure.withLock { $0 }
    }

    func attach(to db: Database, using attach: (Database) throws -> Void) {
        do {
            try attach(db)
        } catch {
            failure.withLock { failure in
                if failure == nil {
                    failure = String(describing: error)
                }
            }
        }
    }
}

/// Owns the iCloud sync engine and its status.
///
/// Read the engine only through this controller. `@Dependency(\.defaultSyncEngine)` has no
/// live value, so a read of it crashes when the engine did not start.
///
/// Account changes: on a sign out or a switch to a different account, the controller writes a
/// backup of all data to `accountChangeBackupDirectory`, and it never deletes local data. The
/// default delegate of the sync engine would delete all local rows.
@MainActor @Observable
public final class SyncController: SyncEngineDelegate {
    /// One iCloud account change that the sync engine reported.
    public struct AccountChange: Equatable, Sendable {
        public enum Kind: String, Equatable, Sendable {
            case signIn = "Sign In"
            case signOut = "Sign Out"
            case switchAccounts = "Switch Accounts"
        }

        public var kind: Kind
        public var date: Date
        /// The backup that the change wrote. Nil for a sign in, or when the backup failed.
        public var backupURL: URL?
        /// Why the backup failed, if it failed.
        public var backupError: String?
    }

    /// The running sync engine. Nil when sync did not start.
    public private(set) var engine: SyncEngine?
    /// Why the sync engine did not start. The app keeps working without sync.
    public private(set) var startError: String?
    public private(set) var lastAccountChange: AccountChange?
    /// The time when the engine last went from synchronizing to not synchronizing.
    public private(set) var lastSyncEnded: Date?
    public private(set) var isSynchronizing = false
    /// The iCloud account status, for example "Available". Nil until the first check.
    public private(set) var accountStatus: String?

    public let accountChangeBackupDirectory: URL
    private let appVersion: String
    private let appBuild: String
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored nonisolated(unsafe) private var statusTask: Task<Void, Never>?
    /// The database that the engine syncs. The account change backup copies it.
    @ObservationIgnored private var database: (any DatabaseWriter)?

    public init(
        accountChangeBackupDirectory: URL = SyncController.defaultAccountChangeBackupDirectory,
        appVersion: String,
        appBuild: String
    ) {
        self.accountChangeBackupDirectory = accountChangeBackupDirectory
        self.appVersion = appVersion
        self.appBuild = appBuild
    }

    deinit {
        statusTask?.cancel()
    }

    /// `Documents/Account Change Backups`. The Files app shows it, so a parent can restore it.
    public nonisolated static var defaultAccountChangeBackupDirectory: URL {
        URL.documentsDirectory.appending(path: "Account Change Backups", directoryHint: .isDirectory)
    }

    // MARK: - Start

    /// Creates and starts the sync engine for `database`. A second call does nothing, so a
    /// retry of the bootstrap never makes a second engine.
    ///
    /// A sync error is kept in `startError` and reported. It does not throw, because the app
    /// must keep working with the same database.
    /// - Returns: The new engine, or nil when it did not start or already exists.
    @discardableResult
    public func start(
        database: any DatabaseWriter,
        metadatabaseAttachment: MetadatabaseAttachment? = nil
    ) -> SyncEngine? {
        start(database: database, metadatabaseAttachment: metadatabaseAttachment, startImmediately: nil)
    }

    /// `startImmediately` false lets a test make an engine that does not run.
    ///
    /// When `metadatabaseAttachment` recorded a failed attach, no engine is made. The engine
    /// would attach the metadatabase only on its own connection, and a damaged metadatabase
    /// cannot hold the sync state. The app keeps working with the main database.
    @discardableResult
    func start(
        database: any DatabaseWriter,
        metadatabaseAttachment: MetadatabaseAttachment? = nil,
        startImmediately: Bool?
    ) -> SyncEngine? {
        guard engine == nil else { return nil }
        if let attachError = metadatabaseAttachment?.error {
            startError = "The iCloud sync data cannot be opened: \(attachError)"
            reportIssue("iCloud sync did not start, because the sync data cannot be opened. "
                + "The app continues without sync. \(attachError)")
            return nil
        }
        do {
            let engine = try SyncEngine(
                for: database,
                tables: Profile.self, BrushingEvent.self, TokenLedgerEntry.self,
                containerIdentifier: GlistenSync.containerIdentifier,
                startImmediately: startImmediately,
                delegate: self,
                logger: Logger(subsystem: "net.brianpartridge.Glisten", category: "CloudKit")
            )
            self.engine = engine
            self.database = database
            startError = nil
            observeStatus(of: engine)
            return engine
        } catch {
            startError = String(describing: error)
            reportIssue(error, "iCloud sync did not start. The app continues without sync.")
            return nil
        }
    }

    /// Sends local changes, then fetches remote changes. Throws when sync is not running.
    public func syncNow() async throws {
        guard let engine else { throw SyncControllerError.notRunning(startError) }
        try await engine.syncChanges()
    }

    /// Reads the iCloud account status. Only the live app asks CloudKit. Other contexts set
    /// "Not checked".
    public func refreshAccountStatus() async {
        @Dependency(\.context) var context
        guard context == .live else {
            accountStatus = "Not checked"
            return
        }
        do {
            let status = try await CKContainer(identifier: GlistenSync.containerIdentifier).accountStatus()
            accountStatus = switch status {
            case .available: "Available"
            case .noAccount: "No Account"
            case .restricted: "Restricted"
            case .couldNotDetermine: "Could Not Determine"
            case .temporarilyUnavailable: "Temporarily Unavailable"
            @unknown default: "Unknown"
            }
        } catch {
            accountStatus = "Error: \(error.localizedDescription)"
        }
    }

    private func observeStatus(of engine: SyncEngine) {
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            var wasSynchronizing = false
            for await isSynchronizing in Observations({ engine.isSynchronizing }) {
                guard let self else { return }
                if wasSynchronizing && !isSynchronizing {
                    self.lastSyncEnded = self.now
                }
                wasSynchronizing = isSynchronizing
                self.isSynchronizing = isSynchronizing
            }
        }
    }

    // MARK: - SyncEngineDelegate

    public func syncEngine(
        _ syncEngine: SyncEngine,
        accountChanged changeType: CKSyncEngine.Event.AccountChange.ChangeType
    ) async {
        let kind: AccountChange.Kind
        switch changeType {
        case .signIn: kind = .signIn
        case .signOut: kind = .signOut
        case .switchAccounts: kind = .switchAccounts
        @unknown default: return
        }
        guard let database else { return }
        accountChanged(kind, database: database)
    }

    /// Records the change. A sign out or a switch writes a backup and keeps all local rows.
    /// This never calls `deleteLocalData()`.
    ///
    /// Known limit (SQLiteData 1.6.6): the kept rows keep the sync metadata of the previous
    /// account. A row that synced to that account and does not change later is not sent to
    /// the new account. A row that changes later is sent: the engine clears the old server
    /// record on `zoneNotFound` or `unknownItem` and sends the row again. A sign in after a
    /// sign out sends only rows that never synced. Version 1.6.6 has no public API that resets
    /// only the metadata. `deleteLocalData()` deletes the rows too. A no-op update of each row
    /// would send all rows, but it marks each field as changed now, so it can overwrite newer
    /// edits that other devices made in the new account. So this keeps the rows and changes
    /// no metadata. The account change backup holds all rows. The owner decides on a fix.
    func accountChanged(_ kind: AccountChange.Kind, database: any DatabaseWriter) {
        var change = AccountChange(kind: kind, date: now)
        if kind != .signIn {
            do {
                change.backupURL = try BackupPackage.writeSafetyBackup(
                    of: database,
                    in: accountChangeBackupDirectory,
                    now: now,
                    appVersion: appVersion,
                    appBuild: appBuild,
                    prefix: BackupPackage.accountChangeBackupPrefix,
                    keep: nil
                )
            } catch {
                change.backupError = error.localizedDescription
                reportIssue(error, "The account change backup failed. The local data is not changed.")
            }
        }
        lastAccountChange = change
    }
}

public enum SyncControllerError: Error, LocalizedError, Equatable {
    case notRunning(String?)

    public var errorDescription: String? {
        switch self {
        case .notRunning(let reason):
            "iCloud sync is not running." + (reason.map { " \($0)" } ?? "")
        }
    }
}
