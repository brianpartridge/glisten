//
//  SyncController.swift
//  Glisten
//

import CloudKit
import Dependencies
import Foundation
import OSLog
import SQLiteData
import Synchronization

/// The iCloud facts that all of Glisten shares.
public enum GlistenSync {
    /// The CloudKit container. The app entitlements list the same identifier.
    public static let containerIdentifier = "iCloud.net.brianpartridge.Glisten"
    /// The tables that sync. A new table goes here and into the backup restore.
    static let tableNames = [
        Profile.tableName, BrushingEvent.tableName, TokenLedgerEntry.tableName, ProfileAlbumSelection.tableName
    ]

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
/// backup of all data to `accountChangeBackupDirectory`. Then it sets `accountChangePrompt`,
/// and the app asks the parent what to do. Only the parent's choice, after the parental gate,
/// calls `deleteLocalData()`. The default delegate of the sync engine would delete all local
/// rows with no question.
///
/// The engine holds its delegate strongly, and the controller holds the engine. So the engine
/// gets a `SyncControllerDelegate`, which holds the controller weakly.
@MainActor @Observable
public final class SyncController {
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
        /// The backup written just before the local data was removed. It also holds the
        /// changes that were saved while the prompt was open.
        public var removalBackupURL: URL?
        /// What the parent chose. Nil for a sign in, or while the question is open.
        public var resolution: Resolution?

        public enum Resolution: Equatable, Sendable {
            case keptLocalData
            case removedLocalData
            case removeFailed(String)
        }
    }

    /// The question that the app asks after a sign out or an account switch.
    public struct AccountChangePrompt: Equatable, Sendable {
        public var kind: AccountChange.Kind
        public var backupURL: URL?
        public var backupError: String?

        /// The parent can remove the data only when the backup holds it.
        public var canRemoveLocalData: Bool { backupURL != nil }

        public var title: String {
            kind == .signOut ? "Signed Out of iCloud" : "iCloud Account Changed"
        }

        public var removeButtonTitle: String {
            kind == .signOut ? "Remove from This iPhone" : "Use New Account"
        }

        public var keepButtonTitle: String { "Keep on This iPhone" }

        public var message: String {
            let change = kind == .signOut
                ? "This iPhone is no longer signed in to iCloud."
                : "This iPhone now uses a different iCloud account."
            guard let backupURL else {
                return """
                    \(change) Glisten could not save a backup, so your data stays on this iPhone. \
                    Reason: \(backupError ?? "Unknown error.")

                    Data that synced to the old account does not upload to a new account until it changes.
                    """
            }
            let backup = """
                Glisten saved a backup of all your data in the Files app: \
                On My iPhone > Glisten > Account Change Backups > \(backupURL.lastPathComponent).
                """
            let remove = kind == .signOut
                ? """
                    \(removeButtonTitle): the data leaves this iPhone. Your data in iCloud does not \
                    change. To get it back, sign in again or restore the backup.
                    """
                : """
                    \(removeButtonTitle): the data leaves this iPhone, and the data in the new \
                    account comes down. To move the old data into the new account, restore the backup.
                    """
            let keep = """
                \(keepButtonTitle): the data stays here. Data that synced to the old account does \
                not upload to a new account until it changes.
                """
            return "\(change) \(backup)\n\n\(remove)\n\n\(keep)"
        }
    }

    /// The running sync engine. Nil when sync did not start.
    public private(set) var engine: SyncEngine?
    /// Why the sync engine did not start. The app keeps working without sync.
    public private(set) var startError: String?
    /// The last account change of this launch and the choice of the parent. The debug menu
    /// shows it.
    public private(set) var lastAccountChange: AccountChange?
    /// The time when the engine last went from synchronizing to not synchronizing.
    public private(set) var lastSyncEnded: Date?
    /// The time when the engine last went from fetching to not fetching. A send alone does not
    /// set it. The photo identifier backfill waits for the first one (issue #96).
    public private(set) var lastFetchEnded: Date?
    /// True while the engine sends or fetches changes.
    public private(set) var isSynchronizing = false
    /// The iCloud account status, for example "Available". Nil until the first check.
    public private(set) var accountStatus: String?
    /// The open question after a sign out or an account switch. Nil when there is none.
    public private(set) var accountChangePrompt: AccountChangePrompt?
    /// The alert that shows `accountChangePrompt`.
    public var isAccountChangeAlertPresented = false
    /// The parental gate before the local data is removed.
    public var isAccountChangeParentalGatePresented = false
    @ObservationIgnored private var didPassAccountChangeParentalGate = false

    /// The folder of the account change backups. These backups are never pruned.
    public let accountChangeBackupDirectory: URL
    private let appVersion: String
    private let appBuild: String
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.glistenLog) private var log
    @ObservationIgnored @Dependency(\.fileSystem) private var fileSystem
    @ObservationIgnored nonisolated(unsafe) private var statusTask: Task<Void, Never>?
    /// The database that the engine syncs. The account change backup copies it.
    @ObservationIgnored private var database: (any DatabaseWriter)?

    /// Makes a controller with no engine. Call `start(database:metadatabaseAttachment:)` to make
    /// and start the engine. `appVersion` and `appBuild` go into the account change backups.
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
    /// A sync error is kept in `startError` and logged. It does not throw, because the app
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
            log.error(
                .sync,
                "iCloud sync did not start, because the sync data cannot be opened. The app continues without sync.",
                privateDetail: attachError
            )
            return nil
        }
        do {
            let engine = try SyncEngine(
                for: database,
                tables: Profile.self, BrushingEvent.self, TokenLedgerEntry.self, ProfileAlbumSelection.self,
                containerIdentifier: GlistenSync.containerIdentifier,
                startImmediately: startImmediately,
                delegate: SyncControllerDelegate(controller: self),
                logger: Logger(subsystem: GlistenLog.subsystem, category: "CloudKit")
            )
            self.engine = engine
            self.database = database
            startError = nil
            observeStatus(of: engine)
            return engine
        } catch {
            startError = String(describing: error)
            log.error(.sync, "iCloud sync did not start. The app continues without sync.", error: error)
            return nil
        }
    }

    /// True when the engine exists and runs. A stopped engine is not nil, so check this, not
    /// `engine != nil`.
    public var isRunning: Bool {
        engine?.isRunning ?? false
    }

    /// Sends local changes, then fetches remote changes. Throws
    /// `SyncControllerError.notRunning` when sync is not running, or the error of the engine.
    ///
    /// A stopped engine returns from `syncChanges()` with no send and no fetch, so it throws
    /// here. Then the caller does not report a sync that did not happen.
    public func syncNow() async throws {
        guard let engine else { throw SyncControllerError.notRunning(startError) }
        guard engine.isRunning else {
            throw SyncControllerError.notRunning(startError ?? SyncControllerError.stoppedReason)
        }
        try await engine.syncChanges()
    }

    /// Runs `work` with the sync engine stopped, then starts the engine again.
    ///
    /// The account change removal is the one use: its backup only reads, and
    /// `deleteLocalData()` handles the engine itself. A restore does not use it. A restore
    /// writes its safety backup and its rows in one write transaction, with the engine running,
    /// so its changes go to iCloud through the live path.
    ///
    /// A local write while the engine is stopped is not lost. In SQLiteData 1.13.0 the sync
    /// triggers write a `PendingRecordZoneChange` in the same transaction as the row, and
    /// `start()` sends it.
    ///
    /// While the engine is stopped, no change from iCloud comes down. Changes from other
    /// devices wait in iCloud and come down after the engine starts. The engine starts again
    /// after `work`, also after an error, but only when it was running before. A start error is
    /// logged. When there is no engine, or the engine is stopped, `work` runs with no pause.
    ///
    /// Known limit: `stop()` does not wait for an event that the engine already handles, so a
    /// fetch that started before the stop can still write its rows.
    public func withSyncPaused<T, E: Error>(_ work: () async throws(E) -> T) async throws(E) -> T {
        guard let engine, engine.isRunning else { return try await work() }
        engine.stop()
        let result: Result<T, E>
        do throws(E) {
            result = .success(try await work())
        } catch {
            result = .failure(error)
        }
        await log.withErrorLogging(.sync, "iCloud sync did not start again after the work.") {
            try await engine.start()
        }
        return try result.get()
    }

    /// Reads the iCloud account status. Only the live app asks CloudKit. Other contexts set
    /// "Not checked". A failed check sets "Error:" and the reason. It never throws.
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
            var wasFetching = false
            for await (isSynchronizing, isFetching) in Observations({
                (engine.isSynchronizing, engine.isFetchingChanges)
            }) {
                guard let self else { return }
                if wasSynchronizing && !isSynchronizing {
                    self.lastSyncEnded = self.now
                }
                if wasFetching && !isFetching {
                    self.lastFetchEnded = self.now
                }
                wasSynchronizing = isSynchronizing
                wasFetching = isFetching
                self.isSynchronizing = isSynchronizing
            }
        }
    }

    // MARK: - Account changes

    /// `SyncControllerDelegate` forwards the account changes of the engine here.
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

    /// Records the change. A sign out or a switch writes a backup, keeps all local rows, and
    /// asks the parent with `accountChangePrompt`. This never calls `deleteLocalData()` itself.
    /// When the backup fails, the prompt offers only to keep the data.
    ///
    /// Each change first closes an open prompt and its parental gate, also a sign in. So a pass
    /// of the gate never removes data under the words of an older change.
    ///
    /// Known limit (SQLiteData 1.13.0) when the parent keeps the data: the kept rows keep the
    /// sync metadata of the previous account. A row that synced to that account and does not
    /// change later is not sent to the new account. A row that changes later is sent. Version
    /// 1.13.0 has no public API that resets only the metadata. A no-op update of each row would
    /// send all rows, but it marks each field as changed now, so it can overwrite newer edits
    /// that other devices made in the new account. So a kept row changes no metadata.
    /// `deleteLocalData()` clears the metadata with the rows. A restore of the backup after it
    /// inserts each row as new, so each row uploads to the new account.
    func accountChanged(_ kind: AccountChange.Kind, database: any DatabaseWriter) {
        accountChangePrompt = nil
        didPassAccountChangeParentalGate = false
        isAccountChangeParentalGatePresented = false
        isAccountChangeAlertPresented = false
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
                    keep: nil,
                    fileSystem: fileSystem
                )
            } catch {
                change.backupError = error.localizedDescription
                log.error(.backup, "The account change backup failed. The local data is not changed.", error: error)
            }
            accountChangePrompt = AccountChangePrompt(
                kind: kind,
                backupURL: change.backupURL,
                backupError: change.backupError
            )
            isAccountChangeAlertPresented = true
        }
        lastAccountChange = change
    }

    // MARK: - Account change prompt

    /// "Keep on This iPhone": the rows stay, with the known limit above.
    public func keepLocalDataButtonTapped() {
        guard accountChangePrompt != nil else { return }
        accountChangePrompt = nil
        isAccountChangeAlertPresented = false
        lastAccountChange?.resolution = .keptLocalData
    }

    /// "Use New Account" or "Remove from This iPhone": opens the parental gate first.
    public func removeLocalDataButtonTapped() {
        guard accountChangePrompt?.canRemoveLocalData == true else { return }
        didPassAccountChangeParentalGate = false
        isAccountChangeAlertPresented = false
        isAccountChangeParentalGatePresented = true
    }

    /// The parent solved the gate. The data is removed when the gate is dismissed.
    public func accountChangeParentalGatePassed() {
        didPassAccountChangeParentalGate = true
    }

    /// The gate closed. After a pass, this writes a new backup and then removes the local data.
    /// After a cancel, the alert shows again, so the parent still makes a choice.
    ///
    /// The backup of the prompt was written when the account changed. A brush or an edit
    /// saved while the prompt was open is not in it. So a new backup is written just before
    /// the delete. If it fails, nothing is deleted. The backup and the delete run with the
    /// engine stopped (`withSyncPaused`), so no sync change commits between them.
    /// `deleteLocalData()` stops the engine itself if it runs, and always starts it at the end.
    ///
    /// The backup only reads, and `deleteLocalData()` drops the triggers before it deletes
    /// the rows. Known limit: a brush or an edit that commits after the removal backup and
    /// before the delete is not in the backup, and the delete removes it.
    public func accountChangeParentalGateDismissed() async {
        isAccountChangeParentalGatePresented = false
        guard accountChangePrompt != nil else { return }
        guard didPassAccountChangeParentalGate else {
            isAccountChangeAlertPresented = true
            return
        }
        didPassAccountChangeParentalGate = false
        accountChangePrompt = nil
        guard let engine, let database else {
            lastAccountChange?.resolution = .removeFailed(SyncControllerError.notRunning(startError).localizedDescription)
            return
        }
        await withSyncPaused {
            do {
                lastAccountChange?.removalBackupURL = try BackupPackage.writeSafetyBackup(
                    of: database,
                    in: accountChangeBackupDirectory,
                    now: now,
                    appVersion: appVersion,
                    appBuild: appBuild,
                    prefix: BackupPackage.accountChangeBackupPrefix,
                    keep: nil,
                    fileSystem: fileSystem
                )
            } catch {
                lastAccountChange?.resolution = .removeFailed(error.localizedDescription)
                log.error(.backup, "The backup before the removal failed. The local data is not removed.", error: error)
                return
            }
            do {
                try await engine.deleteLocalData()
                lastAccountChange?.resolution = .removedLocalData
            } catch {
                lastAccountChange?.resolution = .removeFailed(error.localizedDescription)
                log.error(.sync, "The local data was not removed after an account change.", error: error)
            }
        }
    }
}

/// The delegate of the sync engine. It holds the controller weakly, so the engine does not
/// keep the controller alive. When the controller is gone, an account change does nothing.
/// The engine still has a delegate, so it never deletes the local data by itself.
@MainActor
final class SyncControllerDelegate: SyncEngineDelegate {
    private(set) weak var controller: SyncController?

    init(controller: SyncController) {
        self.controller = controller
    }

    func syncEngine(
        _ syncEngine: SyncEngine,
        accountChanged changeType: CKSyncEngine.Event.AccountChange.ChangeType
    ) async {
        await controller?.syncEngine(syncEngine, accountChanged: changeType)
    }
}

public enum SyncControllerError: Error, LocalizedError, Equatable {
    case notRunning(String?)

    /// The reason of `notRunning` when the engine exists but is stopped.
    public static let stoppedReason = "The sync engine is stopped."

    public var errorDescription: String? {
        switch self {
        case .notRunning(let reason):
            "iCloud sync is not running." + (reason.map { " \($0)" } ?? "")
        }
    }
}
