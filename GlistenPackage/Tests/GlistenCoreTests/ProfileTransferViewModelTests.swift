//
//  ProfileTransferViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies { try $0.bootstrapDatabase() })
@MainActor
struct ProfileTransferViewModelTests {

    private func makeVM(
        profileManager: ProfileManager? = nil,
        dismiss: @escaping () -> Void = {}
    ) -> (ProfileTransferViewModel, ProfileManager) {
        let manager = profileManager ?? ProfileManager()
        let vm = ProfileTransferViewModel(profileManager: manager, dismiss: dismiss)
        return (vm, manager)
    }

    /// Encodes profiles in the LegacyProfile JSON format used by import/export.
    private func legacyJSON(names: [String]) throws -> Data {
        let objects = names.map { name -> [String: Any] in
            [
                "id": UUID().uuidString,
                "name": name,
                "birthday": 0.0,
                "imageRevealStyle": "Bubbles",
                "tintColor": "Blue",
                "brushingEvents": [],
                "brushingReminder": [
                    "morningEnabled": false, "morningHour": 7, "morningMinute": 0,
                    "eveningEnabled": false, "eveningHour": 19, "eveningMinute": 0
                ]
            ]
        }
        return try JSONSerialization.data(withJSONObject: objects)
    }

    // MARK: - Export

    @Test func exportButtonTappedPopulatesDocumentAndShowsExporter() {
        let manager = ProfileManager()
        manager.addProfile(Profile(name: "Alice"))
        manager.addProfile(Profile(name: "Bob"))
        let (vm, _) = makeVM(profileManager: manager)
        vm.exportButtonTapped()
        #expect(vm.exportDocument != nil)
        #expect(vm.state.activeDialog == .fileExporter)
        #expect(vm.state.isError == false)
    }

    @Test func exportWithNoProfilesCreatesValidDocument() {
        let (vm, _) = makeVM()
        vm.exportButtonTapped()
        #expect(vm.exportDocument != nil)
        #expect(vm.state.activeDialog == .fileExporter)
        if let data = vm.exportDocument?.data {
            let decoded = try? JSONSerialization.jsonObject(with: data) as? [Any]
            #expect(decoded?.isEmpty == true)
        }
    }

    // MARK: - Import

    @Test func importButtonTappedShowsFileImporter() {
        let (vm, _) = makeVM()
        vm.importButtonTapped()
        #expect(vm.state.activeDialog == .fileImporter)
    }

    @Test func fileImportedWithValidJSONShowsConfirmation() throws {
        let (vm, _) = makeVM()
        let data = try legacyJSON(names: ["Imported1", "Imported2", "Imported3"])
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_import.json")
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        vm.fileImported(result: .success(tempURL))
        #expect(vm.state.activeDialog == .importConfirmation)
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
        #expect(vm.state.activeDialog == nil)
    }

    @Test func fileImportedWithErrorShowsError() {
        let (vm, _) = makeVM()
        vm.fileImported(result: .failure(CocoaError(.fileReadNoSuchFile)))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage != nil)
    }

    // MARK: - Import Confirmation

    @Test func importConfirmedReplacesProfilesInManager() throws {
        let manager = ProfileManager()
        manager.addProfile(Profile(name: "Old"))
        let (vm, _) = makeVM(profileManager: manager)
        vm.pendingImportData = try legacyJSON(names: ["New1", "New2"])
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
