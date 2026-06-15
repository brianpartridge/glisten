//
//  BrushingHistoryViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct BrushingHistoryViewModelTests {

    private func makeManager(with profile: Profile) -> (ProfileManager, UUID) {
        let suiteName = "BrushingHistoryViewModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let manager = ProfileManager(userDefaults: defaults)
        manager.addProfile(profile)
        return (manager, profile.id)
    }

    @Test func initialStateReflectsProfile() {
        let profile = Profile(
            name: "Emma",
            tintColor: .pink,
            brushingEvents: [
                BrushingEvent(timestamp: Date()),
                BrushingEvent(timestamp: Date().addingTimeInterval(-3600))
            ]
        )
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        #expect(vm.state.totalCount == 2)
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
        #expect(vm.state.hasEvents == true)
        #expect(vm.state.shouldLoadThumbnails == false)
        #expect(vm.groupedEvents.isEmpty == false)
    }

    @Test func emptyProfileHasNoEvents() {
        let profile = Profile(name: "Empty")
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        #expect(vm.state.totalCount == 0)
        #expect(vm.state.hasEvents == false)
        #expect(vm.groupedEvents.isEmpty)
    }

    @Test func viewAppearedSetsShouldLoadThumbnails() {
        let profile = Profile(name: "Test")
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        #expect(vm.state.shouldLoadThumbnails == false)
        vm.viewAppeared()
        #expect(vm.state.shouldLoadThumbnails == true)
    }

    @Test func photoTappedSetsIdentifier() {
        let profile = Profile(name: "Test")
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        vm.photoTapped(identifier: "photo-123")
        #expect(vm.state.fullscreenPhotoIdentifier == "photo-123")
    }

    @Test func longestStreakComputedFromEvents() {
        let cal = Calendar.current
        var events: [BrushingEvent] = []
        for dayOffset in 0..<3 {
            let day = cal.date(byAdding: .day, value: -dayOffset, to: Date())!
            let morning = cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
            let evening = cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
            events.append(BrushingEvent(timestamp: morning))
            events.append(BrushingEvent(timestamp: evening))
        }
        let profile = Profile(name: "Test", brushingEvents: events)
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        #expect(vm.state.longestStreak == 3)
    }

    @Test func longestStreakZeroWithNoCompleteDays() {
        let events = [BrushingEvent(timestamp: Date())]
        let profile = Profile(name: "Test", brushingEvents: events)
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        #expect(vm.state.longestStreak == 0)
    }

    @Test func fullscreenPhotoDismissedClearsState() {
        let profile = Profile(name: "Test")
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        vm.photoTapped(identifier: "photo-123")
        vm.fullscreenPhotoDismissed()
        #expect(vm.state.fullscreenPhotoIdentifier == nil)
    }

    // MARK: - Edit Mode

    @Test func editButtonTappedShowsParentalGate() {
        let profile = Profile(name: "Test")
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        vm.editButtonTapped()
        #expect(vm.state.activeSheet == .parentalGate)
    }

    @Test func parentalGateSucceededEnablesEditing() {
        let profile = Profile(name: "Test")
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        vm.parentalGateSucceeded()
        #expect(vm.state.isEditing == true)
    }

    @Test func doneEditingDisablesEditing() {
        let profile = Profile(name: "Test")
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        vm.parentalGateSucceeded()
        vm.doneEditingTapped()
        #expect(vm.state.isEditing == false)
    }

    @Test func deleteEventRemovesFromProfile() {
        let event = BrushingEvent(timestamp: Date())
        let profile = Profile(name: "Test", brushingEvents: [event])
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        #expect(vm.state.totalCount == 1)
        vm.deleteEvent(event)
        #expect(vm.state.totalCount == 0)
        #expect(manager.getProfile(by: profileId)?.brushingEvents.isEmpty == true)
    }

    @Test func saveEventAddsNewEvent() {
        let profile = Profile(name: "Test")
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        let newEvent = BrushingEvent(timestamp: Date())
        vm.saveEvent(newEvent, replacing: nil)
        #expect(vm.state.totalCount == 1)
        #expect(manager.getProfile(by: profileId)?.brushingEvents.count == 1)
    }

    @Test func saveEventReplacesExistingEvent() {
        let originalEvent = BrushingEvent(timestamp: Date().addingTimeInterval(-3600))
        let profile = Profile(name: "Test", brushingEvents: [originalEvent])
        let (manager, profileId) = makeManager(with: profile)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profileId, photoService: FakePhotoService())

        let updatedTimestamp = Date()
        let updatedEvent = BrushingEvent(id: originalEvent.id, timestamp: updatedTimestamp)
        vm.saveEvent(updatedEvent, replacing: originalEvent.id)
        #expect(vm.state.totalCount == 1)
        let savedEvent = manager.getProfile(by: profileId)?.brushingEvents.first
        #expect(savedEvent?.timestamp == updatedTimestamp)
    }

    @Test func deleteEventCallsOnEventsChanged() {
        let event = BrushingEvent(timestamp: Date())
        let profile = Profile(name: "Test", brushingEvents: [event])
        let (manager, profileId) = makeManager(with: profile)
        var callbackCalled = false
        let vm = BrushingHistoryViewModel(
            profileManager: manager,
            profileId: profileId,
            photoService: FakePhotoService(),
            onEventsChanged: { callbackCalled = true }
        )

        vm.deleteEvent(event)
        #expect(callbackCalled == true)
    }
}
