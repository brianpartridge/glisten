//
//  ProfileDetailViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import Glisten

@MainActor
struct ProfileDetailViewModelTests {

    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeManagerWithProfile(name: String = "Emma", tintColor: ProfileColor = .blue, events: [BrushingEvent] = []) -> (ProfileManager, Profile) {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let profile = Profile(name: name, tintColor: tintColor, brushingEvents: events)
        manager.addProfile(profile)
        return (manager, profile)
    }

    @Test func stateReflectsProfile() {
        let (manager, profile) = makeManagerWithProfile(name: "Emma", tintColor: .pink)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        )

        #expect(vm.state.profileName == "Emma")
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
        #expect(vm.state.brushingEventCount == 0)
    }

    @Test func editButtonTappedCreatesChildVM() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        )

        #expect(vm.editProfileViewModel == nil)
        vm.editButtonTapped()
        #expect(vm.editProfileViewModel != nil)
        #expect(vm.state.showingEditProfile == true)
    }

    @Test func brushingCompletedRefreshesState() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        )

        // Simulate a brushing event being added externally
        var updated = profile
        updated.brushingEvents.append(BrushingEvent(timestamp: Date()))
        manager.updateProfile(updated)

        vm.brushingCompleted()
        #expect(vm.state.brushingEventCount == 1)
        #expect(vm.recentBrushingEvents.count == 1)
    }

    @Test func recentEventsLimitedToThree() {
        let events = (0..<5).map { i in
            BrushingEvent(timestamp: Date().addingTimeInterval(Double(-i) * 3600))
        }
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        )

        #expect(vm.recentBrushingEvents.count == 3)
        #expect(vm.hasMoreBrushingEvents == true)
    }

    @Test func photoTappedAndDismissed() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        )

        vm.photoTapped(identifier: "photo-123")
        #expect(vm.state.selectedPhotoIdentifier == "photo-123")
        #expect(vm.state.showingFullscreenPhoto == true)

        vm.fullscreenPhotoDismissed()
        #expect(vm.state.selectedPhotoIdentifier == nil)
        #expect(vm.state.showingFullscreenPhoto == false)
    }

    @Test func streakStateWithCompletedDays() {
        let cal = Calendar.current
        let today = Date()
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        // Two brushings per day to complete each day
        let events = [
            BrushingEvent(timestamp: cal.date(byAdding: .hour, value: -1, to: today)!),
            BrushingEvent(timestamp: cal.date(byAdding: .hour, value: -2, to: today)!),
            BrushingEvent(timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!),
            BrushingEvent(timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!),
        ]
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        )

        #expect(vm.state.todayBrushCount == 2)
        #expect(vm.state.currentStreak == 2)
        #expect(vm.state.longestStreak == 2)
    }

    @Test func streakStateZeroWithNoEvents() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        )

        #expect(vm.state.todayBrushCount == 0)
        #expect(vm.state.currentStreak == 0)
        #expect(vm.state.longestStreak == 0)
    }

    @Test func onProfileDeletedCallbackInvoked() {
        let (manager, profile) = makeManagerWithProfile()
        var deleteCalled = false
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService(),
            onProfileDeleted: { deleteCalled = true }
        )

        vm.editButtonTapped()
        // Simulate the child VM's delete flow
        vm.editProfileViewModel?.deleteConfirmed()
        #expect(deleteCalled == true)
        #expect(vm.state.profileWasDeleted == true)
    }
}
