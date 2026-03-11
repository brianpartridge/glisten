//
//  ProfileTransferViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import Glisten

@MainActor
struct ProfileTransferViewModelTests {

    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeVM(
        profileManager: ProfileManager? = nil,
        dismiss: @escaping () -> Void = {}
    ) -> (ProfileTransferViewModel, ProfileManager) {
        let manager = profileManager ?? ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileTransferViewModel(profileManager: manager, dismiss: dismiss)
        return (vm, manager)
    }

    // MARK: - Export

    @Test func exportButtonTappedPopulatesDocumentAndShowsExporter() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        manager.addProfile(Profile(name: "Alice"))
        manager.addProfile(Profile(name: "Bob"))
        let (vm, _) = makeVM(profileManager: manager)

        vm.exportButtonTapped()

        #expect(vm.exportDocument != nil)
        #expect(vm.state.showingFileExporter == true)
        #expect(vm.state.isError == false)
    }

    @Test func exportWithNoProfilesCreatesValidDocument() {
        let (vm, _) = makeVM()

        vm.exportButtonTapped()

        #expect(vm.exportDocument != nil)
        #expect(vm.state.showingFileExporter == true)
        // Should be valid JSON for an empty array
        if let data = vm.exportDocument?.data {
            let decoded = try? JSONDecoder().decode([Profile].self, from: data)
            #expect(decoded != nil)
            #expect(decoded?.isEmpty == true)
        }
    }

    // MARK: - Import

    @Test func importButtonTappedShowsFileImporter() {
        let (vm, _) = makeVM()

        vm.importButtonTapped()

        #expect(vm.state.showingFileImporter == true)
    }

    @Test func fileImportedWithValidJSONShowsConfirmation() throws {
        let (vm, _) = makeVM()
        let profiles = [Profile(name: "Imported1"), Profile(name: "Imported2"), Profile(name: "Imported3")]
        let data = try JSONEncoder().encode(profiles)

        // Write to a temp file so we can pass a URL
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_import.json")
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        vm.fileImported(result: .success(tempURL))

        #expect(vm.state.showingImportConfirmation == true)
        #expect(vm.state.importProfileCount == 3)
        #expect(vm.pendingImportData != nil)
    }

    @Test func fileImportedWithInvalidDataShowsError() throws {
        let (vm, _) = makeVM()
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_bad.json")
        try Data("not json".utf8).write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        vm.fileImported(result: .success(tempURL))

        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage != nil)
        #expect(vm.state.showingImportConfirmation == false)
    }

    @Test func fileImportedWithErrorShowsError() {
        let (vm, _) = makeVM()

        vm.fileImported(result: .failure(CocoaError(.fileReadNoSuchFile)))

        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage != nil)
    }

    // MARK: - Import Confirmation

    @Test func importConfirmedReplacesProfilesInManager() throws {
        let manager = ProfileManager(userDefaults: makeDefaults())
        manager.addProfile(Profile(name: "Old"))
        let (vm, _) = makeVM(profileManager: manager)

        let newProfiles = [Profile(name: "New1"), Profile(name: "New2")]
        vm.pendingImportData = try JSONEncoder().encode(newProfiles)

        vm.importConfirmed()

        #expect(manager.profiles.count == 2)
        #expect(manager.profiles.map(\.name).sorted() == ["New1", "New2"])
        #expect(vm.state.isError == false)
        #expect(vm.state.resultMessage != nil)
        #expect(vm.pendingImportData == nil)
    }

    // MARK: - File Exported

    @Test func fileExportedSuccessShowsMessage() {
        let (vm, _) = makeVM()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("test.json")

        vm.fileExported(result: .success(url))

        #expect(vm.state.isError == false)
        #expect(vm.state.resultMessage != nil)
    }

    @Test func fileExportedFailureShowsError() {
        let (vm, _) = makeVM()

        vm.fileExported(result: .failure(CocoaError(.fileWriteOutOfSpace)))

        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage != nil)
    }

    // MARK: - Done

    @Test func doneButtonTappedCallsDismiss() {
        var dismissed = false
        let (vm, _) = makeVM(dismiss: { dismissed = true })

        vm.doneButtonTapped()

        #expect(dismissed == true)
    }
}
