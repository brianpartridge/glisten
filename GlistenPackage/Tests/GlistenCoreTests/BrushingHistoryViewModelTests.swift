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
    private let profileID = UUID(-1)

    private func makeManager(events: [BrushingEvent] = []) -> (ProfileManager, Profile) {
        let manager = ProfileManager()
        let profile = Profile(id: profileID, name: "Emma", birthday: testBirthday, tintColor: .pink)
        manager.addProfile(profile)
        events.forEach { insertEvent($0) }
        return (manager, profile)
    }

    @Test func initialStateReflectsProfile() {
        let events = [
            BrushingEvent(profileID: profileID, timestamp: testNow),
            BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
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
            events.append(BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!))
            events.append(BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!))
        }
        let (manager, profile) = makeManager(events: events)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.longestStreak == 3)
    }

    @Test func longestStreakZeroWithNoCompleteDays() {
        let (manager, profile) = makeManager(events: [BrushingEvent(profileID: profileID, timestamp: testNow)])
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
        let event = BrushingEvent(profileID: profileID, timestamp: testNow)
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
        let originalEvent = BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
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
        let originalEvent = BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-3600), isStreakKeeper: true)
        let (manager, profile) = makeManager(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let savedOriginal = manager.events(for: profile.id).first!
        let updatedTimestamp = testNow
        vm.saveEvent(timestamp: updatedTimestamp, existingEvent: savedOriginal)
        #expect(manager.events(for: profile.id).first?.isStreakKeeper == true)
    }

    /// The edit names only the time column, so a photo that another write set stays.
    @Test func saveEventKeepsAColumnThatAnotherWriteChanged() throws {
        let originalEvent = BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        let (manager, profile) = makeManager(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let staleOriginal = try #require(manager.events(for: profile.id).first)
        try currentDatabase.write { db in
            try BrushingEvent.find(originalEvent.id).update { $0.photoLocalIdentifier = #bind("photo-2") }.execute(db)
        }

        vm.saveEvent(timestamp: testNow, existingEvent: staleOriginal)

        let saved = try #require(manager.events(for: profile.id).first)
        #expect(saved.timestamp == testNow)
        #expect(saved.photoLocalIdentifier == "photo-2")
    }

    /// An edit of an event that another device deleted does not create it again.
    @Test func saveEventDoesNotCreateADeletedEvent() throws {
        let originalEvent = BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        let (manager, profile) = makeManager(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let staleOriginal = try #require(manager.events(for: profile.id).first)
        deleteEvent(originalEvent)

        vm.saveEvent(timestamp: testNow, existingEvent: staleOriginal)

        #expect(manager.events(for: profile.id).isEmpty)
    }

    @Test func deleteEventCallsOnEventsChanged() {
        let event = BrushingEvent(profileID: profileID, timestamp: testNow)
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
                (UUID(-2), profile.id, testNow)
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
        let event = BrushingEvent(profileID: profileID, timestamp: testNow)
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
    @Test func historyObservesABrushFromAnotherWriter() async throws {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())

        @Dependency(\.defaultDatabase) var database
        try await database.write { db in
            try BrushingEvent.insert {
                ($0.id, $0.profileID, $0.timestamp)
            } values: {
                (UUID(-2), profile.id, testNow)
            }
            .execute(db)
        }

        try await waitUntil { vm.state.totalCount == 1 }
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
        events.forEach { insertEvent($0) }
        let package = try DataTransfer.writeBackup(
            of: currentDatabase,
            to: directory.url.appending(path: "Before.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
        events.forEach { deleteEvent($0) }
        return package
    }

    private func restore(_ manager: ProfileManager, _ package: URL, in directory: TemporaryDirectory) throws {
        try DataTransfer.importBackup(
            at: package,
            into: currentDatabase,
            workDir: directory.url.appending(path: "Work"),
            safetyBackupDirectory: directory.url.appending(path: "Safety"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    @Test func restoreReadsTheEventsAgain() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let (manager, profile) = makeManager()
        let package = try backupWithTwoEvents(manager, profileID: profile.id, in: directory)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 0)

        try restore(manager, package, in: directory)
        try await waitUntil { vm.state.totalCount == 2 }

        #expect(vm.state.totalCount == 2)
    }

}
