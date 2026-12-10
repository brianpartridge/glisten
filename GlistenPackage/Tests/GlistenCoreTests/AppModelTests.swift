//
//  AppModelTests.swift
//  GlistenCoreTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct AppModelTests {
    private let emmaID = UUID(-1)
    private let scheduler = FakeNotificationScheduler()

    /// An app model with a plain list view model. Only `appBecameActive()` writes to the
    /// backup folder, so a test that calls it gives a temporary folder.
    private func makeModel(
        backupDirectory: URL = URL(filePath: "/nonexistent/Automatic Backups", directoryHint: .isDirectory),
        onMakeList: () -> Void = {}
    ) -> AppModel {
        AppModel(
            makeProfileListViewModel: {
                onMakeList()
                return ProfileListViewModel(navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
            },
            notificationScheduler: scheduler,
            automaticBackupDirectory: backupDirectory,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    private func backupNames(in directory: TemporaryDirectory) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.url.path)
    }

    // MARK: - Profiles for the onboarding checks

    /// Moved from the test of the `ProfileManager` fetch at init.
    @Test
    func hasProfilesReadsTheStoredProfilesAtInit() async throws {
        insertProfile(Profile(id: emmaID, name: "Persisted", birthday: testBirthday))
        let model = makeModel()

        // The first fetch value can come after the init on a busy CI machine.
        try await waitUntil { model.hasProfiles }
        #expect(model.hasProfiles)
    }

    @Test
    func hasProfilesIsFalseWithNoProfiles() {
        #expect(!makeModel().hasProfiles)
    }

    /// Moved from the test of `ProfileManager.profiles` with a write from outside the screens,
    /// as the sync engine does.
    @Test
    func hasProfilesFollowsAnOutsideInsert() async throws {
        let model = makeModel()
        #expect(!model.hasProfiles)

        try await currentDatabase.write { db in
            try Profile.insert { Profile(id: emmaID, name: "Emma", birthday: testBirthday) }.execute(db)
        }

        try await waitUntil { model.hasProfiles }
        #expect(model.hasProfiles)
    }

    // MARK: - The task

    /// The root view runs `task()`. It runs `ReminderSync`, so an outside reminder change
    /// reschedules.
    @Test
    func taskRunsReminderSync() async throws {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = makeModel()
        let task = Task { await model.task() }
        defer { task.cancel() }

        try await currentDatabase.write { db in
            try Profile.find(emmaID).update { $0.brushingReminder.morningEnabled = true }.execute(db)
        }

        try await waitUntil { scheduler.rescheduleAllCallCount == 1 }
        #expect(scheduler.rescheduleAllCallCount == 1)
    }

    // MARK: - The one list view model

    @Test
    func theListViewModelIsMadeOneTime() {
        var makeCount = 0
        let model = makeModel(onMakeList: { makeCount += 1 })

        let first = model.profileListViewModel
        let second = model.profileListViewModel

        #expect(makeCount == 1)
        #expect(first === second)
    }

    // MARK: - App state

    @Test(.tags(.io), .dependency(\.fileSystem, RealFileSystem()))
    func appBecameActiveWritesABackupAndReschedules() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = makeModel(backupDirectory: directory.url)

        await model.appBecameActive()

        #expect(try backupNames(in: directory) == ["Glisten-Automatic-2026-11-10T10-40-00.000Z.glistenbackup"])
        #expect(scheduler.rescheduleAllCallCount == 1)
        #expect(scheduler.rescheduledProfileIds == [emmaID])
        #expect(model.reminderSync.isInForeground)
    }

    @Test(.tags(.io), .dependency(\.fileSystem, RealFileSystem()))
    func appBecameActiveWithNoProfilesWritesNoBackup() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let model = makeModel(backupDirectory: directory.url)

        await model.appBecameActive()

        #expect(try backupNames(in: directory).isEmpty)
        #expect(scheduler.rescheduleAllCallCount == 1)
    }

    /// The backup folder is a file, so the backup fails. The failure is logged, and the
    /// reminders are still rescheduled.
    @Test(.tags(.io), .dependency(\.fileSystem, RealFileSystem()))
    func aFailedBackupIsLoggedAndTheRemindersStillReschedule() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let blocker = directory.url.appending(path: "not-a-folder")
        try Data("file".utf8).write(to: blocker)
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let recorder = LogRecorder()
        let model = withDependencies {
            $0.glistenLog = recorder.log
        } operation: {
            makeModel(backupDirectory: blocker.appending(path: "Automatic Backups", directoryHint: .isDirectory))
        }

        await model.appBecameActive()

        let entry = try #require(recorder.entries.only)
        #expect(entry.category == .backup)
        #expect(entry.message == "The automatic backup failed.")
        #expect(scheduler.rescheduleAllCallCount == 1)
    }

    @Test(.tags(.io), .dependency(\.fileSystem, RealFileSystem()))
    func appEnteredBackgroundLeavesTheForeground() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let model = makeModel(backupDirectory: directory.url)
        await model.appBecameActive()

        model.appEnteredBackground()

        #expect(!model.reminderSync.isInForeground)
    }
}
