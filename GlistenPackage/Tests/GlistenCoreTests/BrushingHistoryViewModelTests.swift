//
//  BrushingHistoryViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Dependencies
import DependenciesTestSupport
import SQLiteData
@testable import GlistenCore

@Suite(.dependencies {
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct BrushingHistoryViewModelTests {

    private func makeManager(events: [BrushingEvent] = []) -> (ProfileManager, Profile) {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday, tintColor: .pink)
        manager.addProfile(profile)
        for var event in events {
            event.profileID = profile.id
            manager.addEvent(event)
        }
        return (manager, profile)
    }

    @Test func initialStateReflectsProfile() {
        let events = [
            BrushingEvent(timestamp: testNow),
            BrushingEvent(timestamp: testNow.addingTimeInterval(-3600))
        ]
        let (manager, profile) = makeManager(events: events)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 2)
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
        #expect(vm.state.hasEvents == true)
        #expect(vm.groupedEvents.isEmpty == false)
    }

    @Test func emptyProfileHasNoEvents() {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 0)
        #expect(vm.state.hasEvents == false)
        #expect(vm.groupedEvents.isEmpty)
    }

    @Test func viewAppearedSetsShouldLoadThumbnails() {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.shouldLoadThumbnails == false)
        vm.viewAppeared()
        #expect(vm.state.shouldLoadThumbnails == true)
    }

    @Test func photoTappedSetsIdentifier() {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.photoTapped(identifier: "photo-123")
        #expect(vm.state.fullscreenPhotoIdentifier == "photo-123")
    }

    @Test func longestStreakComputedFromEvents() {
        let cal = testCalendar
        var events: [BrushingEvent] = []
        for dayOffset in 0..<3 {
            let day = cal.date(byAdding: .day, value: -dayOffset, to: testNow)!
            events.append(BrushingEvent(timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!))
            events.append(BrushingEvent(timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!))
        }
        let (manager, profile) = makeManager(events: events)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.longestStreak == 3)
    }

    @Test func longestStreakZeroWithNoCompleteDays() {
        let (manager, profile) = makeManager(events: [BrushingEvent(timestamp: testNow)])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.longestStreak == 0)
    }

    @Test func fullscreenPhotoDismissedClearsState() {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.photoTapped(identifier: "photo-123")
        vm.fullscreenPhotoDismissed()
        #expect(vm.state.fullscreenPhotoIdentifier == nil)
    }

    @Test func editButtonTappedShowsParentalGate() {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.editButtonTapped()
        #expect(vm.state.activeSheet == .parentalGate)
    }

    @Test func parentalGateSucceededEnablesEditing() {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.parentalGateSucceeded()
        #expect(vm.state.isEditing == true)
    }

    @Test func doneEditingDisablesEditing() {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.parentalGateSucceeded()
        vm.doneEditingTapped()
        #expect(vm.state.isEditing == false)
    }

    @Test func deleteEventRemovesFromProfile() async throws {
        let event = BrushingEvent(timestamp: testNow)
        let (manager, profile) = makeManager(events: [event])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 1)
        vm.deleteEvent(manager.events(for: profile.id).first!)
        try await vm.$activity.load()
        #expect(vm.state.totalCount == 0)
        #expect(manager.events(for: profile.id).isEmpty)
    }

    @Test func saveEventAddsNewEventWithCorrectProfileID() async throws {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.saveEvent(timestamp: testNow, existingEvent: nil)
        try await vm.$activity.load()
        let events = manager.events(for: profile.id)
        #expect(vm.state.totalCount == 1)
        #expect(events.count == 1)
        #expect(events.first?.profileID == profile.id)
    }

    @Test func saveEventReplacesExistingEvent() {
        let originalEvent = BrushingEvent(timestamp: testNow.addingTimeInterval(-3600))
        let (manager, profile) = makeManager(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let savedOriginal = manager.events(for: profile.id).first!
        // `testNow` is a whole second, which avoids sub-millisecond precision loss through ISO 8601 encoding
        let updatedTimestamp = testNow
        vm.saveEvent(timestamp: updatedTimestamp, existingEvent: savedOriginal)
        #expect(vm.state.totalCount == 1)
        #expect(manager.events(for: profile.id).first?.timestamp == updatedTimestamp)
    }

    @Test func saveEventPreservesStreakKeeperFlagOnEdit() {
        let originalEvent = BrushingEvent(timestamp: testNow.addingTimeInterval(-3600), isStreakKeeper: true)
        let (manager, profile) = makeManager(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let savedOriginal = manager.events(for: profile.id).first!
        let updatedTimestamp = testNow
        vm.saveEvent(timestamp: updatedTimestamp, existingEvent: savedOriginal)
        #expect(manager.events(for: profile.id).first?.isStreakKeeper == true)
    }

    @Test func deleteEventCallsOnEventsChanged() {
        let event = BrushingEvent(timestamp: testNow)
        let (manager, profile) = makeManager(events: [event])
        var callbackCalled = false
        let vm = BrushingHistoryViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService(),
            onEventsChanged: { callbackCalled = true }
        )
        vm.deleteEvent(manager.events(for: profile.id).first!)
        #expect(callbackCalled == true)
    }

    // MARK: - Fetch

    @Test func brushWithoutProfileChangeUpdatesTheHistory() async throws {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let profilesBefore = manager.profiles
        #expect(vm.state.hasEvents == false)

        @Dependency(\.defaultDatabase) var database
        try await database.write { db in
            try BrushingEvent.insert {
                ($0.id, $0.profileID, $0.timestamp)
            } values: {
                (UUID(), profile.id, testNow)
            }
            .execute(db)
        }
        try await vm.$activity.load()

        #expect(manager.profiles == profilesBefore)
        #expect(vm.state.totalCount == 1)
        #expect(vm.state.hasEvents)
        #expect(vm.groupedEvents.count == 1)
    }

    @Test func deleteFromAnotherWriterUpdatesTheHistory() async throws {
        let event = BrushingEvent(timestamp: testNow)
        let (manager, profile) = makeManager(events: [event])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let saved = try #require(manager.events(for: profile.id).first)
        #expect(vm.state.totalCount == 1)

        @Dependency(\.defaultDatabase) var database
        try await database.write { db in
            try BrushingEvent.find(saved.id).delete().execute(db)
        }
        try await vm.$activity.load()

        #expect(vm.state.totalCount == 0)
        #expect(vm.state.hasEvents == false)
        #expect(vm.groupedEvents.isEmpty)
    }

    /// The history updates with no call to `load()`. This is the path that a view uses.
    @Test(.timeLimit(.minutes(1)))
    func historyObservesABrushFromAnotherWriter() async throws {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())

        @Dependency(\.defaultDatabase) var database
        try await database.write { db in
            try BrushingEvent.insert {
                ($0.id, $0.profileID, $0.timestamp)
            } values: {
                (UUID(), profile.id, testNow)
            }
            .execute(db)
        }

        for await count in Observations({ vm.state.totalCount }) where count == 1 {
            break
        }
        #expect(vm.groupedEvents.count == 1)
    }

    /// Writes a backup with two events, removes the events, and returns the backup.
    private func backupWithTwoEvents(
        _ manager: ProfileManager,
        profileID: UUID,
        in directory: TemporaryDirectory
    ) throws -> URL {
        let events = [
            BrushingEvent(profileID: profileID, timestamp: testNow),
            BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        ]
        events.forEach { manager.addEvent($0) }
        let package = try manager.writeBackup(
            to: directory.url.appending(path: "Before.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
        events.forEach { manager.deleteEvent($0) }
        return package
    }

    private func restore(_ manager: ProfileManager, _ package: URL, in directory: TemporaryDirectory) throws {
        try manager.importBackup(
            at: package,
            workDir: directory.url.appending(path: "Work"),
            safetyBackupDirectory: directory.url.appending(path: "Safety"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    /// Lets the listener task run until `condition` is true, or gives up.
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() {
            await Task.yield()
        }
    }

    @Test func restoreReadsTheEventsAgain() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let (manager, profile) = makeManager()
        let package = try backupWithTwoEvents(manager, profileID: profile.id, in: directory)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 0)

        try restore(manager, package, in: directory)
        await waitUntil { vm.state.totalCount == 2 }

        #expect(vm.state.totalCount == 2)
    }

}
