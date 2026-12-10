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
    $0.uuid = .incrementing
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct BrushingHistoryViewModelTests {
    private let profileID = UUID(-1)

    private func seedProfile(events: [BrushingEvent] = []) -> Profile {
        let profile = Profile(id: profileID, name: "Emma", birthday: testBirthday, tintColor: .pink)
        insertProfile(profile)
        events.forEach { insertEvent($0) }
        return profile
    }

    @Test func initialStateReflectsProfile() {
        let events = [
            BrushingEvent(id: UUID(-1001), profileID: profileID, timestamp: testNow),
            BrushingEvent(id: UUID(-1002), profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        ]
        let profile = seedProfile(events: events)
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 2)
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
        #expect(vm.state.hasEvents == true)
        #expect(vm.groupedEvents.isEmpty == false)
    }

    @Test func emptyProfileHasNoEvents() {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 0)
        #expect(vm.state.hasEvents == false)
        #expect(vm.groupedEvents.isEmpty)
    }

    @Test func viewAppearedSetsShouldLoadThumbnails() {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.shouldLoadThumbnails == false)
        vm.viewAppeared()
        #expect(vm.state.shouldLoadThumbnails == true)
    }

    @Test func photoTappedSetsIdentifier() {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        vm.photoTapped(identifier: "photo-123")
        #expect(vm.state.fullscreenPhotoIdentifier == "photo-123")
    }

    @Test func longestStreakComputedFromEvents() {
        let cal = testCalendar
        var events: [BrushingEvent] = []
        for dayOffset in 0..<3 {
            let day = cal.date(byAdding: .day, value: -dayOffset, to: testNow)!
            events.append(BrushingEvent(
                id: testID(site: 1, day: -dayOffset, hour: 8),
                profileID: profileID,
                timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
            ))
            events.append(BrushingEvent(
                id: testID(site: 1, day: -dayOffset, hour: 20),
                profileID: profileID,
                timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
            ))
        }
        let profile = seedProfile(events: events)
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.longestStreak == 3)
    }

    @Test func longestStreakZeroWithNoCompleteDays() {
        let profile = seedProfile(events: [BrushingEvent(id: UUID(-1005), profileID: profileID, timestamp: testNow)])
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.longestStreak == 0)
    }

    @Test func fullscreenPhotoDismissedClearsState() {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        vm.photoTapped(identifier: "photo-123")
        vm.fullscreenPhotoDismissed()
        #expect(vm.state.fullscreenPhotoIdentifier == nil)
    }

    @Test func editButtonTappedShowsParentalGate() {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        vm.editButtonTapped()
        #expect(vm.state.activeSheet == .parentalGate)
    }

    @Test func parentalGateSucceededEnablesEditing() {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        vm.parentalGateSucceeded()
        #expect(vm.state.isEditing == true)
    }

    @Test func doneEditingDisablesEditing() {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        vm.parentalGateSucceeded()
        vm.doneEditingTapped()
        #expect(vm.state.isEditing == false)
    }

    @Test func deleteEventRemovesFromProfile() async throws {
        let event = BrushingEvent(id: UUID(-1006), profileID: profileID, timestamp: testNow)
        let profile = seedProfile(events: [event])
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 1)
        vm.deleteEvent(storedEvents(for: profile.id).first!)
        try await vm.$activity.load()
        #expect(vm.state.totalCount == 0)
        #expect(storedEvents(for: profile.id).isEmpty)
    }

    @Test func saveEventAddsNewEventWithCorrectProfileID() async throws {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        vm.saveEvent(timestamp: testNow, existingEvent: nil)
        try await vm.$activity.load()
        let events = storedEvents(for: profile.id)
        #expect(vm.state.totalCount == 1)
        #expect(events.count == 1)
        #expect(events.first?.profileID == profile.id)
    }

    @Test func saveEventReplacesExistingEvent() {
        let originalEvent = BrushingEvent(id: UUID(-1007), profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        let profile = seedProfile(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        let savedOriginal = storedEvents(for: profile.id).first!
        // `testNow` is a whole second, which avoids sub-millisecond precision loss through ISO 8601 encoding
        let updatedTimestamp = testNow
        vm.saveEvent(timestamp: updatedTimestamp, existingEvent: savedOriginal)
        #expect(vm.state.totalCount == 1)
        #expect(storedEvents(for: profile.id).first?.timestamp == updatedTimestamp)
    }

    @Test func saveEventPreservesStreakKeeperFlagOnEdit() {
        let originalEvent = BrushingEvent(
            id: UUID(-1008),
            profileID: profileID,
            timestamp: testNow.addingTimeInterval(-3600),
            isStreakKeeper: true
        )
        let profile = seedProfile(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        let savedOriginal = storedEvents(for: profile.id).first!
        let updatedTimestamp = testNow
        vm.saveEvent(timestamp: updatedTimestamp, existingEvent: savedOriginal)
        #expect(storedEvents(for: profile.id).first?.isStreakKeeper == true)
    }

    /// The edit names only the time column, so a photo that another write set stays.
    @Test func saveEventKeepsAColumnThatAnotherWriteChanged() throws {
        let originalEvent = BrushingEvent(id: UUID(-1009), profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        let profile = seedProfile(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        let staleOriginal = try #require(storedEvents(for: profile.id).first)
        try currentDatabase.write { db in
            try BrushingEvent.find(originalEvent.id).update { $0.photoLocalIdentifier = #bind("photo-2") }.execute(db)
        }

        vm.saveEvent(timestamp: testNow, existingEvent: staleOriginal)

        let saved = try #require(storedEvents(for: profile.id).first)
        #expect(saved.timestamp == testNow)
        #expect(saved.photoLocalIdentifier == "photo-2")
    }

    /// An edit of an event that another device deleted does not create it again.
    @Test func saveEventDoesNotCreateADeletedEvent() throws {
        let originalEvent = BrushingEvent(id: UUID(-1010), profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        let profile = seedProfile(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        let staleOriginal = try #require(storedEvents(for: profile.id).first)
        deleteEvent(originalEvent)

        vm.saveEvent(timestamp: testNow, existingEvent: staleOriginal)

        #expect(storedEvents(for: profile.id).isEmpty)
    }

    @Test func deleteEventCallsOnEventsChanged() {
        let event = BrushingEvent(id: UUID(-1011), profileID: profileID, timestamp: testNow)
        let profile = seedProfile(events: [event])
        var callbackCalled = false
        let vm = BrushingHistoryViewModel(
            profileId: profile.id,
            photoService: FakePhotoService(),
            onEventsChanged: { callbackCalled = true }
        )
        vm.deleteEvent(storedEvents(for: profile.id).first!)
        #expect(callbackCalled == true)
    }

    // MARK: - Fetch

    @Test func brushWithoutProfileChangeUpdatesTheHistory() async throws {
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        let profilesBefore = allProfiles()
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

        #expect(allProfiles() == profilesBefore)
        #expect(vm.state.totalCount == 1)
        #expect(vm.state.hasEvents)
        #expect(vm.groupedEvents.count == 1)
    }

    @Test func deleteFromAnotherWriterUpdatesTheHistory() async throws {
        let event = BrushingEvent(id: UUID(-1012), profileID: profileID, timestamp: testNow)
        let profile = seedProfile(events: [event])
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        let saved = try #require(storedEvents(for: profile.id).first)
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
        let profile = seedProfile()
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())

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
        profileID: UUID,
        in directory: TemporaryDirectory
    ) throws -> URL {
        let events = [
            BrushingEvent(id: UUID(-1013), profileID: profileID, timestamp: testNow),
            BrushingEvent(id: UUID(-1014), profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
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

    private func restore(_ package: URL, in directory: TemporaryDirectory) throws {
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

    @Test(.tags(.io), .dependency(\.fileSystem, RealFileSystem())) func restoreReadsTheEventsAgain() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let profile = seedProfile()
        let package = try backupWithTwoEvents(profileID: profile.id, in: directory)
        let vm = BrushingHistoryViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 0)

        try restore(package, in: directory)
        try await waitUntil { vm.state.totalCount == 2 }

        #expect(vm.state.totalCount == 2)
    }

}
