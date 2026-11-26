//
//  ProfileTransferViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
import SQLiteData
@testable import GlistenCore

@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileTransferViewModelTests {

    private func makeVM(
        profileManager: ProfileManager? = nil,
        dismiss: @escaping () -> Void = {},
        readFile: @escaping (URL) throws -> Data = { url in
            Issue.record("Unexpected file read: \(url)")
            throw CocoaError(.fileReadUnknown)
        }
    ) -> (ProfileTransferViewModel, ProfileManager) {
        let manager = profileManager ?? ProfileManager()
        let vm = ProfileTransferViewModel(
            profileManager: manager,
            dismiss: dismiss,
            readFile: readFile
        )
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
        manager.addProfile(Profile(name: "Alice", birthday: testBirthday))
        manager.addProfile(Profile(name: "Bob", birthday: testBirthday))
        let (vm, _) = makeVM(profileManager: manager)
        vm.exportButtonTapped()
        #expect(vm.exportDocument != nil)
        #expect(vm.state.activeDialog == .fileExporter)
        #expect(vm.state.isError == false)
    }

    @Test func exportFilenameUsesTheDateDependency() {
        let (vm, _) = makeVM()
        vm.exportButtonTapped()
        #expect(vm.exportFilename == "GlistenProfiles-2026-11-10.json")
    }

    @Test(.dependencies {
        $0.date.now = testNow
        $0.calendar = .fixed("Pacific/Kiritimati")
    })
    func exportFilenameUsesTheCalendarTimeZone() {
        // testNow is 10:40 UTC, which is already the next day at UTC+14.
        let (vm, _) = makeVM()
        vm.exportButtonTapped()
        #expect(vm.exportFilename == "GlistenProfiles-2026-11-11.json")
    }

    @Test func exportWithNoProfilesCreatesValidDocument() {
        let (vm, _) = makeVM()
        vm.exportButtonTapped()
        #expect(vm.exportDocument != nil)
        #expect(vm.state.activeDialog == .fileExporter)
        if let data = vm.exportDocument?.data {
            let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            #expect(decoded?["formatVersion"] as? Int == 3)
            #expect((decoded?["profiles"] as? [Any])?.isEmpty == true)
        }
    }

    @Test(.dependencies { $0.defaultDatabase = try DatabaseQueue() })
    func exportReadFailureShowsErrorAndNoDocument() {
        var manager: ProfileManager?
        withKnownIssue {
            manager = ProfileManager()
        }
        guard let manager else { return }
        let (vm, _) = makeVM(profileManager: manager)
        vm.exportButtonTapped()
        #expect(vm.exportDocument == nil)
        #expect(vm.state.activeDialog == nil)
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix("Export failed:") == true)
    }

    // MARK: - Import

    @Test func importButtonTappedShowsFileImporter() {
        let (vm, _) = makeVM()
        vm.importButtonTapped()
        #expect(vm.state.activeDialog == .fileImporter)
    }

    /// A URL that the tests never read from disk. The injected `readFile` closure gives the data.
    private let importURL = URL(fileURLWithPath: "/nonexistent/GlistenProfiles.json")

    @Test func fileImportedWithValidJSONShowsConfirmation() throws {
        let data = try legacyJSON(names: ["Imported1", "Imported2", "Imported3"])
        var readURLs: [URL] = []
        let (vm, _) = makeVM(readFile: { url in
            readURLs.append(url)
            return data
        })
        vm.fileImported(result: .success(importURL))
        #expect(readURLs == [importURL])
        #expect(vm.state.activeDialog == .importConfirmation)
        #expect(vm.state.importProfileCount == 3)
        #expect(vm.pendingImportData == data)
        #expect(vm.state.isError == false)
    }

    @Test func fileImportedWithVersionTwoFileShowsConfirmation() throws {
        let source = ProfileManager()
        source.addProfile(Profile(name: "Alice", birthday: testBirthday))
        source.addProfile(Profile(name: "Bob", birthday: testBirthday))
        let data = try source.exportData()
        let (vm, _) = makeVM(readFile: { _ in data })
        vm.fileImported(result: .success(importURL))
        #expect(vm.state.activeDialog == .importConfirmation)
        #expect(vm.state.importProfileCount == 2)
        #expect(vm.pendingImportData == data)
        #expect(vm.state.isError == false)
    }

    @Test func fileImportedWithNewerVersionShowsError() {
        let (vm, _) = makeVM(readFile: { _ in Data(#"{"formatVersion": 99}"#.utf8) })
        vm.fileImported(result: .success(importURL))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.contains("version 99") == true)
        #expect(vm.state.activeDialog == nil)
        #expect(vm.pendingImportData == nil)
    }

    @Test func fileImportedWithInvalidDataShowsError() {
        let (vm, _) = makeVM(readFile: { _ in Data("not json".utf8) })
        vm.fileImported(result: .success(importURL))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage != nil)
        #expect(vm.state.activeDialog == nil)
        #expect(vm.pendingImportData == nil)
    }

    @Test func fileImportedWithReadErrorShowsError() {
        let (vm, _) = makeVM(readFile: { _ in throw CocoaError(.fileReadNoPermission) })
        vm.fileImported(result: .success(importURL))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix("Import failed:") == true)
        #expect(vm.state.activeDialog == nil)
        #expect(vm.pendingImportData == nil)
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
        manager.addProfile(Profile(name: "Old", birthday: testBirthday))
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
        vm.fileExported(result: .success(URL(fileURLWithPath: "/nonexistent/test.json")))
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
