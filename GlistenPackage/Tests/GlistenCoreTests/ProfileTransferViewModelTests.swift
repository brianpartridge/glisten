//
//  ProfileTransferViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Dependencies
import DependenciesTestSupport
import SQLiteData
@testable import GlistenCore

@Suite(.tags(.io), .dependencies {
    $0.fileSystem = RealFileSystem()
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileTransferViewModelTests {
    /// The temporary folders of one test. Each test removes its root folder.
    private struct Folders {
        let root: TemporaryDirectory
        var work: URL { root.url.appending(path: "Work") }
        var safety: URL { root.url.appending(path: "Pre-Import Backups") }
        var picked: URL { root.url.appending(path: "Picked") }

        init() throws {
            root = try TemporaryDirectory()
            try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
        }
    }

    private nonisolated static func copyItem(from source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }

    private func makeVM(
        folders: Folders,
        notificationScheduler: FakeNotificationScheduler = FakeNotificationScheduler(),
        dismiss: @escaping () -> Void = {},
        copyPickedItem: @escaping (URL, URL) throws -> Void = ProfileTransferViewModelTests.copyItem(from:to:),
        readFile: @escaping (URL) throws -> Data = { url in
            Issue.record("Unexpected file read: \(url)")
            throw CocoaError(.fileReadUnknown)
        },
        syncBeforeRestore: (@MainActor () async throws -> Void)? = nil
    ) -> ProfileTransferViewModel {
        ProfileTransferViewModel(
            dismiss: dismiss,
            notificationScheduler: notificationScheduler,
            appVersion: "1.2",
            appBuild: "34",
            workDirectory: folders.work,
            safetyBackupDirectory: folders.safety,
            copyPickedItem: copyPickedItem,
            readFile: readFile,
            syncBeforeRestore: syncBeforeRestore
        )
    }

    /// Encodes profiles in the LegacyProfile JSON format used by import/export.
    private func legacyJSON(names: [String]) throws -> Data {
        let objects = names.enumerated().map { index, name -> [String: Any] in
            [
                "id": UUID(-(100 + index)).uuidString,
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

    /// Writes a backup package of `names` into the picked folder, as if from the Files app.
    private func pickedPackage(names: [String], folders: Folders) throws -> URL {
        for profile in allProfiles() {
            deleteProfile(profile)
        }
        for (index, name) in names.enumerated() {
            insertProfile(Profile(id: testID(site: 1, hour: index), name: name, birthday: testBirthday))
        }
        return try DataTransfer.writeBackup(
            of: currentDatabase,
            to: folders.picked.appending(path: "Glisten-2026-11-10.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    private func contents(of directory: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()) ?? []
    }

    /// A URL that the tests never read from disk. The injected `readFile` closure gives the data.
    private let jsonURL = URL(fileURLWithPath: "/nonexistent/GlistenProfiles.json")

    // MARK: - Back up

    @Test func backUpButtonTappedWritesAPackageAndShowsTheExporter() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        insertProfile(Profile(id: UUID(-1002), name: "Alice", birthday: testBirthday))
        insertProfile(Profile(id: UUID(-1003), name: "Bob", birthday: testBirthday))
        let vm = makeVM(folders: folders)

        vm.backUpButtonTapped()

        let document = try #require(vm.exportDocument)
        #expect(vm.state.activeDialog == .fileExporter)
        #expect(vm.state.isError == false)
        #expect(vm.exportFilename == "Glisten-2026-11-10.glistenbackup")
        #expect(document.packageURL.lastPathComponent == "Glisten-2026-11-10.glistenbackup")
        #expect(contents(of: document.packageURL) == ["Glisten.sqlite", "manifest.json"])
        let summary = try DataTransfer.inspectBackup(at: document.packageURL, workDir: folders.work)
        #expect(summary == BackupSummary(profileCount: 2, createdAt: testNow, appVersion: "1.2"))
    }

    @Test func backUpButtonHasItsTitle() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders)
        #expect(vm.state.backUpButtonTitle == "Back Up All Data")
    }

    @Test(.dependencies {
        $0.date.now = testNow
        $0.calendar = .fixed("Pacific/Kiritimati")
    })
    func backUpFilenameUsesTheCalendarTimeZone() throws {
        // testNow is 10:40 UTC, which is already the next day at UTC+14.
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders)
        vm.backUpButtonTapped()
        #expect(vm.exportFilename == "Glisten-2026-11-11.glistenbackup")
    }

    @Test func backUpFailureShowsErrorAndNoDocument() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        // A file where the work folder must be, so the folder cannot be made.
        try Data("blocked".utf8).write(to: folders.work)
        let vm = makeVM(folders: folders)

        vm.backUpButtonTapped()

        #expect(vm.exportDocument == nil)
        #expect(vm.state.activeDialog == nil)
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix("Backup failed:") == true)
    }

    @Test func fileExportedSuccessShowsMessageAndRemovesTheTemporaryPackage() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        insertProfile(Profile(id: UUID(-1004), name: "Alice", birthday: testBirthday))
        let vm = makeVM(folders: folders)
        vm.backUpButtonTapped()
        #expect(contents(of: folders.work).count == 1)

        vm.fileExported(result: .success(URL(fileURLWithPath: "/nonexistent/Glisten.glistenbackup")))

        #expect(vm.state.isError == false)
        #expect(vm.state.resultMessage == "Backed up 1 profile.")
        #expect(vm.exportDocument == nil)
        #expect(contents(of: folders.work).isEmpty)
    }

    /// The message counts the profiles in the package, also a profile that arrived by sync
    /// after the screen opened.
    @Test func backupMessageCountsTheProfilesInThePackage() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        insertProfile(Profile(id: UUID(-1005), name: "Alice", birthday: testBirthday))
        let vm = makeVM(folders: folders)

        @Dependency(\.defaultDatabase) var database
        // A full row, so the profile is readable. A row with no `imageRevealStyle` or
        // `tintColor` cannot be read (#91).
        try database.write { db in
            try Profile.insert { Profile(id: UUID(-1006), name: "Ben", birthday: testBirthday) }.execute(db)
        }
        #expect(try database.read { db in try Profile.fetchCount(db) } == 2)
        vm.backUpButtonTapped()
        vm.fileExported(result: .success(URL(fileURLWithPath: "/nonexistent/Glisten.glistenbackup")))

        #expect(vm.state.resultMessage == "Backed up 2 profiles.")
    }

    @Test func fileExportedFailureShowsErrorAndRemovesTheTemporaryPackage() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders)
        vm.backUpButtonTapped()

        vm.fileExported(result: .failure(CocoaError(.fileWriteOutOfSpace)))

        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix("Backup failed:") == true)
        #expect(contents(of: folders.work).isEmpty)
    }

    @Test func exportCancelledRemovesTheTemporaryPackage() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders)
        vm.backUpButtonTapped()

        vm.exportCancelled()

        #expect(vm.exportDocument == nil)
        #expect(contents(of: folders.work).isEmpty)
    }

    // MARK: - Import

    @Test func importButtonTappedShowsFileImporter() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders)
        vm.importButtonTapped()
        #expect(vm.state.activeDialog == .fileImporter)
    }

    @Test func fileImportedWithPackageShowsTheSummary() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["Ada", "Grace", "Alan"], folders: folders)
        var copies: [URL] = []
        let vm = makeVM(folders: folders, copyPickedItem: { source, destination in
            copies.append(source)
            try FileManager.default.copyItem(at: source, to: destination)
        })

        vm.fileImported(result: .success(package))

        #expect(copies == [package])
        #expect(vm.state.activeDialog == .importConfirmation)
        #expect(vm.state.isError == false)
        let summary = try #require(vm.state.importSummary)
        #expect(summary.kind == .package)
        #expect(summary.profileCount == 3)
        #expect(summary.createdText?.contains("Nov 10, 2026") == true)
        #expect(vm.state.importConfirmationTitle == "Replace All Data?")
        #expect(vm.state.importConfirmationMessage.hasPrefix(
            "This replaces all current data with 3 profiles from the backup from Nov 10, 2026"
        ))
        #expect(vm.state.importConfirmationMessage.hasSuffix(
            "Glisten saves a copy of the current data first."
        ))
    }

    @Test func fileImportedWithJSONShowsTheSummary() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let data = try legacyJSON(names: ["Imported1", "Imported2", "Imported3"])
        var readURLs: [URL] = []
        let vm = makeVM(folders: folders, readFile: { url in
            readURLs.append(url)
            return data
        })

        vm.fileImported(result: .success(jsonURL))

        #expect(readURLs == [jsonURL])
        #expect(vm.state.activeDialog == .importConfirmation)
        #expect(vm.state.importSummary == .init(profileCount: 3, createdText: nil, kind: .json))
        #expect(vm.state.importConfirmationMessage == "This replaces all current data with 3 profiles "
            + "from the file. Glisten saves a copy of the current data first.")
        #expect(vm.state.isError == false)
    }

    @Test func fileImportedWithVersionTwoFileShowsTheSummary() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        insertProfile(Profile(id: UUID(-1007), name: "Alice", birthday: testBirthday))
        insertProfile(Profile(id: UUID(-1008), name: "Bob", birthday: testBirthday))
        let data = try DataTransfer.exportData(from: currentDatabase)
        let vm = makeVM(folders: folders, readFile: { _ in data })

        vm.fileImported(result: .success(jsonURL))

        #expect(vm.state.activeDialog == .importConfirmation)
        #expect(vm.state.importSummary?.profileCount == 2)
    }

    @Test func fileImportedWithNewerSchemaShowsTheUpdateMessage() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["Ada"], folders: folders)
        let databaseURL = package.appending(path: BackupPackage.databaseFilename)
        let queue = try DatabaseQueue(path: databaseURL.path)
        try queue.write { db in
            try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('A future migration')")
        }
        try queue.close()
        let manifestURL = package.appending(path: BackupPackage.manifestFilename)
        var manifest = try JSONDecoder().decode(BackupManifest.self, from: Data(contentsOf: manifestURL))
        manifest.migrations.append("A future migration")
        manifest.databaseSHA256 = try BackupPackage.sha256(of: databaseURL, fileSystem: RealFileSystem())
        try JSONEncoder().encode(manifest).write(to: manifestURL)
        let vm = makeVM(folders: folders)

        vm.fileImported(result: .success(package))

        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage == "Import failed: This backup was made by a newer version of Glisten. "
            + "Update Glisten, then try again.")
        #expect(vm.state.activeDialog == nil)
        #expect(vm.state.importSummary == nil)
        #expect(contents(of: folders.work).isEmpty)
    }

    @Test func fileImportedWithNewerJSONVersionShowsError() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders, readFile: { _ in Data(#"{"formatVersion": 99}"#.utf8) })
        vm.fileImported(result: .success(jsonURL))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.contains("version 99") == true)
        #expect(vm.state.activeDialog == nil)
        #expect(vm.state.importSummary == nil)
    }

    @Test func fileImportedWithInvalidDataShowsError() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders, readFile: { _ in Data("not json".utf8) })
        vm.fileImported(result: .success(jsonURL))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix("Import failed:") == true)
        #expect(vm.state.activeDialog == nil)
        #expect(vm.state.importSummary == nil)
    }

    @Test func fileImportedWithReadErrorShowsError() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders, readFile: { _ in throw CocoaError(.fileReadNoPermission) })
        vm.fileImported(result: .success(jsonURL))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix("Import failed:") == true)
        #expect(vm.state.activeDialog == nil)
    }

    @Test func fileImportedWithPackageCopyErrorShowsError() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders, copyPickedItem: { _, _ in throw CocoaError(.fileReadNoPermission) })
        vm.fileImported(result: .success(URL(fileURLWithPath: "/nonexistent/Glisten.glistenbackup")))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix("Import failed:") == true)
        #expect(vm.state.activeDialog == nil)
        #expect(contents(of: folders.work).isEmpty)
    }

    @Test func fileImportedWithErrorShowsError() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders)
        vm.fileImported(result: .failure(CocoaError(.fileReadNoSuchFile)))
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix("Import failed:") == true)
    }

    // MARK: - Import Confirmation

    @Test func importConfirmedWithPackageReplacesDataAndNamesTheSafetyBackup() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["New1", "New2"], folders: folders)
        insertProfile(Profile(id: UUID(-1009), name: "Old", birthday: testBirthday))
        let scheduler = FakeNotificationScheduler()
        let vm = makeVM(folders: folders, notificationScheduler: scheduler)
        vm.fileImported(result: .success(package))

        await vm.importConfirmed()

        #expect(allProfiles().map(\.name).sorted() == ["New1", "New2"])
        #expect(scheduler.rescheduleAllCallCount == 1)
        // The reschedule reads the profiles after the restore.
        #expect(scheduler.rescheduledProfileIds == allProfiles().map(\.id))
        #expect(vm.state.profileCount == 2)
        #expect(vm.state.isError == false)
        let safetyName = "Glisten-Pre-Import-2026-11-10T10-40-00.000Z.glistenbackup"
        #expect(vm.state.resultMessage == "Restored 2 profiles. The old data is saved in "
            + "Pre-Import Backups as \(safetyName).")
        #expect(contents(of: folders.safety) == [safetyName])
        #expect(vm.state.importSummary == nil)
        #expect(contents(of: folders.work).isEmpty)
    }

    @Test func importConfirmedWithJSONReplacesDataAndNamesTheSafetyBackup() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        insertProfile(Profile(id: UUID(-1010), name: "Old", birthday: testBirthday))
        let data = try legacyJSON(names: ["New1", "New2"])
        let scheduler = FakeNotificationScheduler()
        let vm = makeVM(
            folders: folders, notificationScheduler: scheduler, readFile: { _ in data }
        )
        vm.fileImported(result: .success(jsonURL))

        await vm.importConfirmed()

        #expect(allProfiles().map(\.name).sorted() == ["New1", "New2"])
        #expect(scheduler.rescheduleAllCallCount == 1)
        #expect(vm.state.isError == false)
        #expect(vm.state.resultMessage?.contains("Glisten-Pre-Import-2026-11-10T10-40-00.000Z.glistenbackup") == true)
        #expect(contents(of: folders.safety).count == 1)
    }

    @Test func importConfirmedStopsWhenTheSafetyBackupFails() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["New1"], folders: folders)
        insertProfile(Profile(id: UUID(-1011), name: "Old", birthday: testBirthday))
        try Data("blocked".utf8).write(to: folders.safety)
        let scheduler = FakeNotificationScheduler()
        let vm = makeVM(folders: folders, notificationScheduler: scheduler)
        vm.fileImported(result: .success(package))

        await vm.importConfirmed()

        #expect(scheduler.rescheduleAllCallCount == 0)
        // The picked package was made in the same database, so New1 is there too.
        #expect(allProfiles().map(\.name).sorted() == ["New1", "Old"])
        #expect(vm.state.isError == true)
        #expect(vm.state.resultMessage?.hasPrefix(
            "Import failed: Glisten could not save a copy of the current data, so nothing changed."
        ) == true)
        #expect(contents(of: folders.work).isEmpty)
    }

    @Test func importConfirmedSyncsBeforeTheRestore() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        insertProfile(Profile(id: UUID(-1012), name: "Old", birthday: testBirthday))
        let data = try legacyJSON(names: ["New1"])
        var namesAtSync: [String]?
        let vm = makeVM(
            folders: folders,
            readFile: { _ in data },
            syncBeforeRestore: { namesAtSync = allProfiles().map(\.name) }
        )
        vm.fileImported(result: .success(jsonURL))

        await vm.importConfirmed()

        #expect(namesAtSync == ["Old"])
        #expect(allProfiles().map(\.name) == ["New1"])
        #expect(vm.state.resultMessage?.contains("iCloud") == false)
    }

    @Test func importConfirmedStillRestoresWhenTheSyncFails() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        insertProfile(Profile(id: UUID(-1013), name: "Old", birthday: testBirthday))
        let data = try legacyJSON(names: ["New1"])
        let vm = makeVM(
            folders: folders,
            readFile: { _ in data },
            syncBeforeRestore: { throw CocoaError(.featureUnsupported) }
        )
        vm.fileImported(result: .success(jsonURL))

        await vm.importConfirmed()

        #expect(allProfiles().map(\.name) == ["New1"])
        #expect(vm.state.isError == false)
        #expect(vm.state.resultMessage?.hasSuffix(
            "iCloud sync did not finish first, so other devices can add back recent changes."
        ) == true)
    }

    /// While the sync before a restore runs, Done, Back Up, Restore, a new pick, and Cancel
    /// do nothing. The picked copy stays until the restore ends, so the restore reads it.
    @Test func actionsDuringTheSyncBeforeARestoreAreIgnored() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["New1", "New2"], folders: folders)
        insertProfile(Profile(id: UUID(-1014), name: "Old", birthday: testBirthday))
        var dismissed = false
        var vmDuringSync: ProfileTransferViewModel?
        var workDuringSync: [String] = []
        var isRestoringDuringSync = false
        let vm = makeVM(
            folders: folders,
            dismiss: { dismissed = true },
            syncBeforeRestore: {
                guard let vm = vmDuringSync else { return }
                isRestoringDuringSync = vm.state.isRestoring
                vm.doneButtonTapped()
                vm.importButtonTapped()
                vm.fileImported(result: .success(package))
                vm.importCancelled()
                vm.backUpButtonTapped()
                await vm.importConfirmed()
                workDuringSync = (try? FileManager.default.contentsOfDirectory(atPath: folders.work.path)) ?? []
            }
        )
        vmDuringSync = vm
        vm.fileImported(result: .success(package))
        #expect(vm.state.activeDialog == .importConfirmation)
        #expect(vm.state.isRestoring == false)

        await vm.importConfirmed()

        #expect(isRestoringDuringSync)
        #expect(dismissed == false)
        #expect(workDuringSync.count == 1)
        #expect(workDuringSync.first?.hasPrefix("Picked-") == true)
        #expect(vm.exportDocument == nil)
        #expect(allProfiles().map(\.name).sorted() == ["New1", "New2"])
        #expect(vm.state.isError == false)
        #expect(vm.state.isRestoring == false)
        #expect(contents(of: folders.work).isEmpty)
        #expect(contents(of: folders.safety).count == 1)
    }

    @Test func importCancelledRemovesThePickedCopy() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["New1"], folders: folders)
        insertProfile(Profile(id: UUID(-1015), name: "Old", birthday: testBirthday))
        let vm = makeVM(folders: folders)
        vm.fileImported(result: .success(package))
        #expect(contents(of: folders.work).count == 1)

        vm.importCancelled()
        await vm.importConfirmed()

        // The picked package was made in the same database, so New1 is there too.
        #expect(allProfiles().map(\.name).sorted() == ["New1", "Old"])
        #expect(vm.state.importSummary == nil)
        #expect(contents(of: folders.work).isEmpty)
        #expect(contents(of: package) == ["Glisten.sqlite", "manifest.json"])
    }

    // MARK: - Force all rows to iCloud

    @Test func forceAllRowsIsOffByDefaultAndHasItsWords() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let vm = makeVM(folders: folders)

        #expect(vm.state.forcesAllRows == false)
        #expect(vm.state.forceAllRowsTitle == "Force all rows to iCloud")
        #expect(vm.state.forceAllRowsFooter.contains("Writes every row, also unchanged rows."))
        #expect(vm.state.forceAllRowsFooter.contains("also edits that did not sync yet"))

        vm.forceAllRowsToggled(true)
        #expect(vm.state.forcesAllRows)
        vm.forceAllRowsToggled(false)
        #expect(vm.state.forcesAllRows == false)
    }

    @Test func confirmationNamesTheForcedRestoreOfAPackage() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["Ada"], folders: folders)
        let vm = makeVM(folders: folders)
        vm.fileImported(result: .success(package))
        let plain = vm.state.importConfirmationMessage

        vm.forceAllRowsToggled(true)

        #expect(vm.state.importConfirmationMessage == plain + "\n\nForce all rows to iCloud is on. "
            + "Every row uploads, and the backup wins over older edits on other devices.")
    }

    @Test func confirmationSaysTheToggleDoesNotApplyToJSON() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let data = try legacyJSON(names: ["Ada"])
        let vm = makeVM(folders: folders, readFile: { _ in data })
        vm.forceAllRowsToggled(true)

        vm.fileImported(result: .success(jsonURL))

        #expect(vm.state.importConfirmationMessage.hasSuffix(
            "\n\nForce all rows to iCloud does not apply to a JSON file."
        ))
    }

    @Test(arguments: [false, true])
    func packageRestoreWritesEachRowOnlyWithTheToggle(forcesAllRows: Bool) async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["Ada", "Grace"], folders: folders)
        let vm = makeVM(folders: folders)
        vm.forceAllRowsToggled(forcesAllRows)
        vm.fileImported(result: .success(package))
        try installWriteCounter(in: currentDatabase)

        await vm.importConfirmed()

        // The database already holds the rows of the package.
        #expect(try writeLog(in: currentDatabase).count == (forcesAllRows ? 2 : 0))
        #expect(vm.state.isError == false)
        let note = " Every row was written, so every row uploads to iCloud."
        #expect(vm.state.resultMessage?.hasSuffix(note) == forcesAllRows)
    }

    @Test func jsonRestoreIgnoresTheToggle() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let data = try legacyJSON(names: ["Ada"])
        let first = makeVM(folders: folders, readFile: { _ in data })
        first.fileImported(result: .success(jsonURL))
        await first.importConfirmed()
        let vm = makeVM(folders: folders, readFile: { _ in data })
        vm.forceAllRowsToggled(true)
        vm.fileImported(result: .success(jsonURL))
        try installWriteCounter(in: currentDatabase)

        await vm.importConfirmed()

        #expect(try writeLog(in: currentDatabase).isEmpty)
        #expect(vm.state.isError == false)
        #expect(vm.state.resultMessage?.contains("Every row was written") == false)
    }

    @Test func theToggleCannotChangeWhileARestoreRuns() async throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        let package = try pickedPackage(names: ["Ada"], folders: folders)
        var vmDuringSync: ProfileTransferViewModel?
        let vm = makeVM(folders: folders, syncBeforeRestore: {
            vmDuringSync?.forceAllRowsToggled(true)
        })
        vmDuringSync = vm
        vm.fileImported(result: .success(package))
        try installWriteCounter(in: currentDatabase)

        await vm.importConfirmed()

        #expect(vm.state.forcesAllRows == false)
        #expect(try writeLog(in: currentDatabase).isEmpty)
    }

    // MARK: - Done

    @Test func doneButtonTappedCallsDismiss() throws {
        let folders = try Folders()
        defer { folders.root.remove() }
        var dismissed = false
        let vm = makeVM(folders: folders, dismiss: { dismissed = true })
        vm.doneButtonTapped()
        #expect(dismissed == true)
    }
}
