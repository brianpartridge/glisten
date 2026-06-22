//
//  BrushingHistoryViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies { try $0.bootstrapDatabase() })
@MainActor
struct BrushingHistoryViewModelTests {

    private func makeManager(events: [BrushingEvent] = []) -> (ProfileManager, Profile) {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", tintColor: .pink)
        manager.addProfile(profile)
        for var event in events {
            event.profileID = profile.id
            manager.addEvent(event)
        }
        return (manager, profile)
    }

    @Test func initialStateReflectsProfile() {
        let events = [
            BrushingEvent(timestamp: Date()),
            BrushingEvent(timestamp: Date().addingTimeInterval(-3600))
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
        let cal = Calendar.current
        var events: [BrushingEvent] = []
        for dayOffset in 0..<3 {
            let day = cal.date(byAdding: .day, value: -dayOffset, to: Date())!
            events.append(BrushingEvent(timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!))
            events.append(BrushingEvent(timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!))
        }
        let (manager, profile) = makeManager(events: events)
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.longestStreak == 3)
    }

    @Test func longestStreakZeroWithNoCompleteDays() {
        let (manager, profile) = makeManager(events: [BrushingEvent(timestamp: Date())])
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

    @Test func deleteEventRemovesFromProfile() {
        let event = BrushingEvent(timestamp: Date())
        let (manager, profile) = makeManager(events: [event])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.totalCount == 1)
        vm.deleteEvent(manager.events(for: profile.id).first!)
        #expect(vm.state.totalCount == 0)
        #expect(manager.events(for: profile.id).isEmpty)
    }

    @Test func saveEventAddsNewEventWithCorrectProfileID() {
        let (manager, profile) = makeManager()
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.saveEvent(timestamp: Date(), existingEvent: nil)
        let events = manager.events(for: profile.id)
        #expect(vm.state.totalCount == 1)
        #expect(events.count == 1)
        #expect(events.first?.profileID == profile.id)
    }

    @Test func saveEventReplacesExistingEvent() {
        let originalEvent = BrushingEvent(timestamp: Date().addingTimeInterval(-3600))
        let (manager, profile) = makeManager(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let savedOriginal = manager.events(for: profile.id).first!
        // Use a whole-second timestamp to avoid sub-millisecond precision loss through ISO 8601 encoding
        let updatedTimestamp = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
        vm.saveEvent(timestamp: updatedTimestamp, existingEvent: savedOriginal)
        #expect(vm.state.totalCount == 1)
        #expect(manager.events(for: profile.id).first?.timestamp == updatedTimestamp)
    }

    @Test func saveEventPreservesStreakKeeperFlagOnEdit() {
        let originalEvent = BrushingEvent(timestamp: Date().addingTimeInterval(-3600), isStreakKeeper: true)
        let (manager, profile) = makeManager(events: [originalEvent])
        let vm = BrushingHistoryViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        let savedOriginal = manager.events(for: profile.id).first!
        let updatedTimestamp = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
        vm.saveEvent(timestamp: updatedTimestamp, existingEvent: savedOriginal)
        #expect(manager.events(for: profile.id).first?.isStreakKeeper == true)
    }

    @Test func deleteEventCallsOnEventsChanged() {
        let event = BrushingEvent(timestamp: Date())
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
}
