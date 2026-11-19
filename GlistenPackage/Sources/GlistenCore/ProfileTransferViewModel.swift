//
//  ProfileTransferViewModel.swift
//  Glisten
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - FileDocument

public struct GlistenBackupDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.json] }

    public var data: Data

    public init(data: Data) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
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

        public var profileCount: Int = 0
        public var activeDialog: ActiveDialog?
        public var importProfileCount: Int = 0
        public var resultMessage: String?
        public var isError: Bool = false

        public init() {}
    }

    public var state = ViewState()
    public var exportDocument: GlistenBackupDocument?
    public var exportFilename: String = "GlistenProfiles.json"
    public var pendingImportData: Data?

    private let profileManager: ProfileManager
    private let dismiss: () -> Void
    private let currentDate: () -> Date
    private let readFile: (URL) throws -> Data

    /// - Parameter readFile: Reads the bytes of a file that the file importer picked.
    ///   The default reads the real file with security-scoped access. Tests pass a closure
    ///   that returns data in memory, so they never touch the disk.
    public init(
        profileManager: ProfileManager,
        dismiss: @escaping () -> Void,
        currentDate: @escaping () -> Date = { Date() },
        readFile: @escaping (URL) throws -> Data = ProfileTransferViewModel.readSecurityScopedFile(at:)
    ) {
        self.profileManager = profileManager
        self.dismiss = dismiss
        self.currentDate = currentDate
        self.readFile = readFile
        state.profileCount = profileManager.profiles.count
    }

    /// Reads a file from outside the app sandbox, such as a file that the file importer picked.
    public nonisolated static func readSecurityScopedFile(at url: URL) throws -> Data {
        guard url.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileReadNoPermission)
        }
        defer { url.stopAccessingSecurityScopedResource() }
        return try Data(contentsOf: url)
    }

    // MARK: - Actions

    private static let filenameDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    public func exportButtonTapped() {
        do {
            let data = try profileManager.exportData()
            exportDocument = GlistenBackupDocument(data: data)
            let dateSuffix = Self.filenameDateFormatter.string(from: currentDate())
            exportFilename = "GlistenProfiles-\(dateSuffix).json"
            state.activeDialog = .fileExporter
        } catch {
            state.resultMessage = "Export failed: \(error.localizedDescription)"
            state.isError = true
        }
    }

    public func importButtonTapped() {
        state.activeDialog = .fileImporter
    }

    public func fileImported(result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                let data = try readFile(url)
                let profiles = try JSONDecoder().decode([LegacyProfile].self, from: data)
                pendingImportData = data
                state.importProfileCount = profiles.count
                state.activeDialog = .importConfirmation
            } catch {
                state.resultMessage = "Import failed: \(error.localizedDescription)"
                state.isError = true
            }
        case .failure(let error):
            state.resultMessage = "Import failed: \(error.localizedDescription)"
            state.isError = true
        }
    }

    public func importConfirmed() {
        guard let data = pendingImportData else { return }
        do {
            try profileManager.importProfiles(from: data)
            state.profileCount = profileManager.profiles.count
            state.resultMessage = "Imported \(profileManager.profiles.count) profiles successfully."
            state.isError = false
        } catch {
            state.resultMessage = "Import failed: \(error.localizedDescription)"
            state.isError = true
        }
        pendingImportData = nil
    }

    public func fileExported(result: Result<URL, Error>) {
        switch result {
        case .success:
            state.resultMessage = "Exported \(state.profileCount) profiles successfully."
            state.isError = false
        case .failure(let error):
            state.resultMessage = "Export failed: \(error.localizedDescription)"
            state.isError = true
        }
    }

    public func doneButtonTapped() {
        dismiss()
    }
}
