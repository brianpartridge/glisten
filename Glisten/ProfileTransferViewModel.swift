//
//  ProfileTransferViewModel.swift
//  Glisten
//

import Foundation

@MainActor @Observable
final class ProfileTransferViewModel {
    var state = ProfileTransferView.ViewState()
    var exportDocument: GlistenBackupDocument?
    var pendingImportData: Data?

    private let profileManager: ProfileManager
    private let dismiss: () -> Void

    init(profileManager: ProfileManager, dismiss: @escaping () -> Void) {
        self.profileManager = profileManager
        self.dismiss = dismiss
        state.profileCount = profileManager.profiles.count
    }

    // MARK: - Actions

    func exportButtonTapped() {
        do {
            let data = try profileManager.exportData()
            exportDocument = GlistenBackupDocument(data: data)
            state.showingFileExporter = true
        } catch {
            state.resultMessage = "Export failed: \(error.localizedDescription)"
            state.isError = true
        }
    }

    func importButtonTapped() {
        state.showingFileImporter = true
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
                state.showingImportConfirmation = true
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
