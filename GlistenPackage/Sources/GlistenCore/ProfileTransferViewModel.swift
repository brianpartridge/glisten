//
//  ProfileTransferViewModel.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - FileDocument

/// A backup package for the file exporter. It gives the package folder that
/// `DataTransfer.writeBackup` wrote. The app never opens a backup as a document.
public struct GlistenBackupDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.glistenBackup] }

    public var packageURL: URL

    public init(packageURL: URL) {
        self.packageURL = packageURL
    }

    public init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: packageURL, options: .immediate)
    }
}

// MARK: - ViewModel

@MainActor @Observable
public final class ProfileTransferViewModel {
    public struct ViewState: Equatable, Sendable {
        public enum ActiveDialog: Equatable, Sendable {
            case fileExporter
            case fileImporter
            case importConfirmation
        }

        /// The facts about a picked file that the import confirmation shows.
        public struct ImportSummary: Equatable, Sendable {
            public enum Kind: Equatable, Sendable {
                case package
                case json
            }

            public var profileCount: Int
            /// The backup date and time, for a package. Nil for a JSON file.
            public var createdText: String?
            public var kind: Kind
        }

        /// The number of profiles that the last backup or restore wrote. The screen shows it
        /// only in a result message, so it is set by the action, not read live: a backup uses
        /// the count in its manifest, and a restore uses the profile count of the file in its
        /// `DataTransfer.ImportResult`.
        public var profileCount: Int = 0
        public var activeDialog: ActiveDialog?
        public var importSummary: ImportSummary?
        public var resultMessage: String?
        public var isError: Bool = false
        /// True from the confirmation of a restore until the restore ends, also while the
        /// sync before the restore runs. The screen turns off its buttons and cannot be
        /// dismissed, and the view model ignores each action that could change the restore.
        public var isRestoring: Bool = false
        /// "Force all rows to iCloud". Off by default. It applies only to a package restore.
        /// With it on, the restore writes each row, also a row that is equal to its live row.
        public var forcesAllRows: Bool = false

        public let backUpButtonTitle = "Back Up All Data"
        public let importButtonTitle = "Restore from Backup"
        public let navigationTitle = "Back Up and Restore"
        public let importConfirmationTitle = "Replace All Data?"
        public let forceAllRowsTitle = "Force all rows to iCloud"
        public let forceAllRowsFooter = "Writes every row, also unchanged rows. Each field gets a change time "
            + "of now, so the backup wins over every edit from another device that is older, also edits "
            + "that did not sync yet. Every row uploads again."

        /// The message of the import confirmation.
        public var importConfirmationMessage: String {
            guard let summary = importSummary else { return "" }
            let profiles = summary.profileCount == 1 ? "1 profile" : "\(summary.profileCount) profiles"
            let source = switch summary.kind {
            case .package:
                "the backup from \(summary.createdText ?? "an unknown date")"
            case .json:
                "the file"
            }
            let message = "This replaces all current data with \(profiles) from \(source). "
                + "Glisten saves a copy of the current data first."
            guard forcesAllRows else { return message }
            return switch summary.kind {
            case .package:
                message + "\n\nForce all rows to iCloud is on. Every row uploads, and the backup wins "
                    + "over older edits on other devices."
            case .json:
                message + "\n\nForce all rows to iCloud does not apply to a JSON file."
            }
        }

        public init() {}
    }

    private enum PendingImport {
        case package(URL)
        case json(Data)
    }

    public var state = ViewState()
    public var exportDocument: GlistenBackupDocument?
    public var exportFilename: String = ""

    @ObservationIgnored private var pendingImport: PendingImport?
    @ObservationIgnored private var exportDirectory: URL?
    @ObservationIgnored private var pickedDirectory: URL?

    private let dismiss: () -> Void
    private let notificationScheduler: any NotificationScheduler
    private let appVersion: String
    private let appBuild: String
    private let workDirectory: URL
    private let safetyBackupDirectory: URL
    private let copyPickedItem: (URL, URL) throws -> Void
    private let readFile: (URL) throws -> Data
    private let syncBeforeRestore: (@MainActor () async throws -> Void)?
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.glistenLog) private var log
    @ObservationIgnored @Dependency(\.fileSystem) private var fileSystem

    /// - Parameters:
    ///   - notificationScheduler: Reschedules the brushing reminders after an import, so the
    ///     reminders match the restored profiles.
    ///   - workDirectory: A folder for temporary files: the export package and the copy of a
    ///     picked package. Each action removes its files when it is done.
    ///   - safetyBackupDirectory: The folder for the backup of the current data that each
    ///     import writes first.
    ///   - copyPickedItem: Copies a picked item (first URL) to a new place (second URL). The
    ///     default uses security-scoped access and file coordination.
    ///   - readFile: Reads the bytes of a picked JSON file. The default uses security-scoped
    ///     access when it is given. Tests give data in memory.
    ///   - syncBeforeRestore: Runs before each restore. The app sends and fetches iCloud
    ///     changes, so the restore starts from the newest data. If it fails, the restore still
    ///     runs, and the result message warns that other devices can add back recent changes.
    public init(
        dismiss: @escaping () -> Void,
        notificationScheduler: any NotificationScheduler,
        appVersion: String,
        appBuild: String,
        workDirectory: URL,
        safetyBackupDirectory: URL,
        copyPickedItem: @escaping (URL, URL) throws -> Void = ProfileTransferViewModel.copySecurityScopedItem(from:to:),
        readFile: @escaping (URL) throws -> Data = ProfileTransferViewModel.readSecurityScopedFile(at:),
        syncBeforeRestore: (@MainActor () async throws -> Void)? = nil
    ) {
        self.dismiss = dismiss
        self.notificationScheduler = notificationScheduler
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.workDirectory = workDirectory
        self.safetyBackupDirectory = safetyBackupDirectory
        self.copyPickedItem = copyPickedItem
        self.readFile = readFile
        self.syncBeforeRestore = syncBeforeRestore
    }

    /// A folder in the temporary directory for the transfer screen's files.
    public nonisolated static var defaultWorkDirectory: URL {
        FileManager.default.temporaryDirectory.appending(path: "Backup Work", directoryHint: .isDirectory)
    }

    /// `Documents/Pre-Import Backups`. The Files app shows it, so a parent can restore it.
    public nonisolated static var defaultSafetyBackupDirectory: URL {
        URL.documentsDirectory.appending(path: "Pre-Import Backups", directoryHint: .isDirectory)
    }

    /// Reads a file from outside the app sandbox, such as a file that the file importer picked.
    public nonisolated static func readSecurityScopedFile(at url: URL) throws -> Data {
        // A file in the app's own folders needs no security-scoped access, so the read also
        // runs when the access is not given.
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer { if isAccessing { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }

    /// Copies a picked file or package to `destination`.
    ///
    /// An item in the app's own folders needs no security-scoped access, so the copy also runs
    /// when the access is not given. File coordination downloads an item that is in iCloud.
    public nonisolated static func copySecurityScopedItem(from source: URL, to destination: URL) throws {
        let isAccessing = source.startAccessingSecurityScopedResource()
        defer { if isAccessing { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            do {
                try FileManager.default.copyItem(at: url, to: destination)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError {
            throw error
        }
    }

    // MARK: - Actions

    /// Writes a backup package of all data into a new folder in the work folder, then opens the
    /// file exporter. It does nothing while a restore runs. A failure removes the folder and
    /// shows an error.
    public func backUpButtonTapped() {
        guard !state.isRestoring else { return }
        removeExportDirectory()
        let directory = workDirectory.appending(path: "Export-\(UUID().uuidString)", directoryHint: .isDirectory)
        let filename = BackupPackage.filename(for: now, calendar: calendar)
        do {
            try fileSystem.createDirectory(at: directory, withIntermediateDirectories: true)
            exportDirectory = directory
            let packageURL = try DataTransfer.writeBackup(
                of: database,
                to: directory.appending(path: filename, directoryHint: .isDirectory),
                now: now,
                appVersion: appVersion,
                appBuild: appBuild
            )
            state.profileCount = try BackupPackage.readManifest(in: packageURL, fileSystem: fileSystem).profileCount
            exportDocument = GlistenBackupDocument(packageURL: packageURL)
            exportFilename = filename
            state.activeDialog = .fileExporter
        } catch {
            removeExportDirectory()
            showError("Backup failed: \(error.localizedDescription)")
        }
    }

    /// Sets "Force all rows to iCloud". It does nothing while a restore runs.
    public func forceAllRowsToggled(_ isOn: Bool) {
        guard !state.isRestoring else { return }
        state.forcesAllRows = isOn
    }

    public func importButtonTapped() {
        guard !state.isRestoring else { return }
        state.activeDialog = .fileImporter
    }

    /// Copies a picked package into the work folder and checks it, or reads a picked JSON
    /// export. Then it asks for confirmation with the profile count of the file. It writes no
    /// row. It does nothing while a restore runs. A failure shows an error.
    public func fileImported(result: Result<URL, Error>) {
        guard !state.isRestoring else { return }
        removePickedDirectory()
        pendingImport = nil
        state.importSummary = nil
        switch result {
        case .success(let url):
            do {
                if url.pathExtension.lowercased() == BackupPackage.pathExtension {
                    try preparePackageImport(from: url)
                } else {
                    try prepareJSONImport(from: url)
                }
                state.activeDialog = .importConfirmation
            } catch {
                removePickedDirectory()
                pendingImport = nil
                state.importSummary = nil
                showError("Import failed: \(error.localizedDescription)")
            }
        case .failure(let error):
            showError("Import failed: \(error.localizedDescription)")
        }
    }

    /// Runs the confirmed restore. The restore owns the folder of the picked copy: it takes
    /// the folder from `pickedDirectory`, so no other action can remove it while the sync
    /// before the restore runs, and the cleanup removes only that folder.
    ///
    /// It first runs `syncBeforeRestore`. A failed sync adds a warning, and the restore still
    /// runs. The restore writes a safety backup and replaces all rows in one write transaction.
    /// Then it reschedules all reminders. A failed restore changes no row and shows an error.
    /// With `forcesAllRows` on, a package restore also writes each row that is equal to its
    /// live row, so each row uploads to iCloud again.
    public func importConfirmed() async {
        guard !state.isRestoring, let pendingImport else { return }
        self.pendingImport = nil
        let restoreDirectory = pickedDirectory
        pickedDirectory = nil
        let forcesAllRows = state.forcesAllRows
        state.isRestoring = true
        defer {
            if let restoreDirectory {
                try? fileSystem.removeItem(at: restoreDirectory)
            }
            state.importSummary = nil
            state.isRestoring = false
        }
        var syncWarning = ""
        if let syncBeforeRestore {
            do {
                try await syncBeforeRestore()
            } catch {
                syncWarning = " iCloud sync did not finish first, so other devices can add back recent changes."
            }
        }
        do {
            // The sync engine keeps running. Each import writes its safety backup and the
            // restore in one write transaction, so no sync write can commit between them.
            let result = try runImport(pendingImport, forcesAllRows: forcesAllRows)
            notificationScheduler.rescheduleAll(readingFrom: database, log: log)
            let forcedRows: Bool = if case .package = pendingImport { forcesAllRows } else { false }
            state.profileCount = result.profileCount
            let profiles = state.profileCount == 1 ? "1 profile" : "\(state.profileCount) profiles"
            state.resultMessage = "Restored \(profiles). The old data is saved in "
                + "Pre-Import Backups as \(result.safetyBackup.lastPathComponent)."
                + (forcedRows ? " Every row was written, so every row uploads to iCloud." : "")
                + syncWarning
            state.isError = false
        } catch {
            showError("Import failed: \(error.localizedDescription)")
        }
    }

    public func importCancelled() {
        guard !state.isRestoring else { return }
        pendingImport = nil
        state.importSummary = nil
        removePickedDirectory()
    }

    public func fileExported(result: Result<URL, Error>) {
        removeExportDirectory()
        switch result {
        case .success:
            let profiles = state.profileCount == 1 ? "1 profile" : "\(state.profileCount) profiles"
            state.resultMessage = "Backed up \(profiles)."
            state.isError = false
        case .failure(let error):
            showError("Backup failed: \(error.localizedDescription)")
        }
    }

    public func exportCancelled() {
        removeExportDirectory()
    }

    public func doneButtonTapped() {
        guard !state.isRestoring else { return }
        removeExportDirectory()
        removePickedDirectory()
        dismiss()
    }

    // MARK: - Private

    /// `forcesAllRows` applies only to a package. A JSON import always writes only the rows
    /// that differ.
    private func runImport(_ pendingImport: PendingImport, forcesAllRows: Bool) throws -> DataTransfer.ImportResult {
        switch pendingImport {
        case .package(let url):
            try DataTransfer.importBackup(
                at: url,
                into: database,
                workDir: workDirectory,
                safetyBackupDirectory: safetyBackupDirectory,
                now: now,
                appVersion: appVersion,
                appBuild: appBuild,
                forceAllRows: forcesAllRows
            )
        case .json(let data):
            try DataTransfer.importExport(
                data,
                into: database,
                safetyBackupDirectory: safetyBackupDirectory,
                now: now,
                appVersion: appVersion,
                appBuild: appBuild
            )
        }
    }

    private func preparePackageImport(from url: URL) throws {
        let directory = workDirectory.appending(path: "Picked-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fileSystem.createDirectory(at: directory, withIntermediateDirectories: true)
        pickedDirectory = directory
        let copy = directory.appending(path: url.lastPathComponent, directoryHint: .isDirectory)
        try copyPickedItem(url, copy)
        let summary = try DataTransfer.inspectBackup(at: copy, workDir: workDirectory)
        pendingImport = .package(copy)
        state.importSummary = ViewState.ImportSummary(
            profileCount: summary.profileCount,
            createdText: summary.createdAt.map(formattedDate),
            kind: .package
        )
    }

    private func prepareJSONImport(from url: URL) throws {
        let data = try readFile(url)
        let profileCount = try DataTransfer.exportProfileCount(in: data)
        pendingImport = .json(data)
        state.importSummary = ViewState.ImportSummary(profileCount: profileCount, createdText: nil, kind: .json)
    }

    /// For example "Nov 10, 2026 at 10:40 AM", in the calendar's time zone and locale.
    private func formattedDate(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? Locale(identifier: "en_US_POSIX")
        return date.formatted(style)
    }

    private func showError(_ message: String) {
        state.resultMessage = message
        state.isError = true
    }

    private func removeExportDirectory() {
        if let exportDirectory {
            try? fileSystem.removeItem(at: exportDirectory)
        }
        exportDirectory = nil
        exportDocument = nil
    }

    private func removePickedDirectory() {
        if let pickedDirectory {
            try? fileSystem.removeItem(at: pickedDirectory)
        }
        pickedDirectory = nil
    }
}
