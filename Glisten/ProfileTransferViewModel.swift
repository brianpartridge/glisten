//
//  ProfileTransferViewModel.swift
//  Glisten
//

import Foundation

@MainActor @Observable
final class ProfileTransferViewModel {
    var state = ProfileTransferView.ViewState()
    var exportDocument: GlistenBackupDocument?
    var exportFilename: String = "GlistenProfiles.json"
    var pendingImportData: Data?

    private let profileManager: ProfileManager
    private let dismiss: () -> Void
    private let currentDate: () -> Date

    init(profileManager: ProfileManager, dismiss: @escaping () -> Void, currentDate: @escaping () -> Date = { Date() }) {
        self.profileManager = profileManager
        self.dismiss = dismiss
        self.currentDate = currentDate
        state.profileCount = profileManager.profiles.count
    }

    // MARK: - Actions

    private static let filenameDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    func exportButtonTapped() {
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

    func importButtonTapped() {
        state.activeDialog = .fileImporter
    }

    func fileImported(result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                guard url.startAccessingSecurityScopedResource() else {
                    throw CocoaError(.fileReadNoPermission)
                }
                defer { url.stopAccessingSecurityScopedResource() }
                let data = try Data(contentsOf: url)
                let profiles = try JSONDecoder().decode([Profile].self, from: data)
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

    func importConfirmed() {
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

    func fileExported(result: Result<URL, Error>) {
        switch result {
        case .success:
            state.resultMessage = "Exported \(state.profileCount) profiles successfully."
            state.isError = false
        case .failure(let error):
            state.resultMessage = "Export failed: \(error.localizedDescription)"
            state.isError = true
        }
    }

    func doneButtonTapped() {
        dismiss()
    }
}
