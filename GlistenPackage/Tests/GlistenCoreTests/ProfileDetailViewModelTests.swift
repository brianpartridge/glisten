//
//  ProfileDetailViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct ProfileDetailViewModelTests {

    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeManagerWithProfile(
        name: String = "Emma",
        tintColor: ProfileColor = .blue,
        birthday: Date = Date(),
        events: [BrushingEvent] = []
    ) -> (ProfileManager, Profile) {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let profile = Profile(name: name, birthday: birthday, tintColor: tintColor, brushingEvents: events)
        manager.addProfile(profile)
        return (manager, profile)
    }

    @Test func stateReflectsProfile() {
        let (manager, profile) = makeManagerWithProfile(name: "Emma", tintColor: .pink)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        #expect(vm.state.profileName == "Emma")
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
        #expect(vm.state.brushingEventCount == 0)
        #expect(vm.state.todayPrompt?.title == "Brush twice a day")
        #expect(vm.state.todayPrompt?.buttonTitle == "Start Brushing")
    }

    @Test func birthdayStatusMessageIsDerivedFromState() {
        let (manager, profile) = makeManagerWithProfile(birthday: Date())
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        #expect(vm.state.statusMessages.count == 1)
        #expect(vm.state.statusMessages.first?.id == "birthday")
        #expect(vm.state.statusMessages.first?.text == "Happy Birthday, Emma!")
    }

    @Test func editButtonTappedCreatesChildVM() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        #expect(vm.editProfileViewModel == nil)
        vm.editButtonTapped()
        #expect(vm.editProfileViewModel != nil)
        #expect(vm.state.activeSheet == .editProfile)
    }

    @Test func brushingCompletedRefreshesState() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        // Simulate a brushing event being added externally
        var updated = profile
        updated.brushingEvents.append(BrushingEvent(timestamp: Date()))
        manager.updateProfile(updated)

        vm.brushingCompleted()
        #expect(vm.state.brushingEventCount == 1)
        #expect(vm.todayBrushingEvents.count == 1)
    }

    @Test func previousEventsLimitedToThree() {
        // 5 events from yesterday (not today) to test previous events limit
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let events = (0..<5).map { i in
            BrushingEvent(timestamp: yesterday.addingTimeInterval(Double(-i) * 3600))
        }
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        #expect(vm.previousBrushingEvents.count == 3)
        #expect(vm.hasMorePreviousEvents == true)
    }

    @Test func todayEventsAreSeparateFromPrevious() {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let events = [
            BrushingEvent(timestamp: Date().addingTimeInterval(-60)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-120)),
            BrushingEvent(timestamp: yesterday),
        ]
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        #expect(vm.todayBrushingEvents.count == 2)
        #expect(vm.previousBrushingEvents.count == 1)
    }

    @Test func photoTappedAndDismissed() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        vm.photoTapped(identifier: "photo-123")
        #expect(vm.state.fullscreenPhotoIdentifier == "photo-123")

        vm.fullscreenPhotoDismissed()
        #expect(vm.state.fullscreenPhotoIdentifier == nil)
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
            photoService: FakePhotoService()
        )

        #expect(vm.state.todayBrushCount == 2)
        #expect(vm.state.currentStreak == 2)
        #expect(vm.state.todayPrompt?.title == "Great job continuing your 2-day streak")
        #expect(vm.state.todayPrompt?.subtitle == "Today's brushing is complete.")
        #expect(vm.state.todayPrompt?.buttonTitle == "Brush Again Anyway")
    }

    @Test func streakStateZeroWithNoEvents() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        #expect(vm.state.todayBrushCount == 0)
        #expect(vm.state.currentStreak == 0)
        #expect(vm.state.todayPrompt?.title == "Brush twice a day")
        #expect(vm.state.todayPrompt?.subtitle == nil)
        #expect(vm.state.todayPrompt?.buttonTitle == "Start Brushing")
    }

    @Test func todayPromptEncouragesSecondBrushWhenNoStreakAndOneBrushToday() {
        let event = BrushingEvent(timestamp: Date().addingTimeInterval(-300))
        let (manager, profile) = makeManagerWithProfile(events: [event])
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        #expect(vm.state.todayBrushCount == 1)
        #expect(vm.state.currentStreak == 0)
        #expect(vm.state.todayPrompt?.title == "Brush again today to start a streak")
        #expect(vm.state.todayPrompt?.buttonTitle == "Start Brushing")
    }

    @Test func todayPromptEncouragesContinuingActiveStreak() {
        let cal = Calendar.current
        let today = Date()
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let dayBeforeYesterday = cal.date(byAdding: .day, value: -2, to: today)!
        let events = [
            BrushingEvent(timestamp: cal.date(byAdding: .hour, value: -1, to: today)!),
            BrushingEvent(timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!),
            BrushingEvent(timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!),
            BrushingEvent(timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: dayBeforeYesterday)!),
            BrushingEvent(timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: dayBeforeYesterday)!)
        ]
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        #expect(vm.state.currentStreak == 2)
        #expect(vm.state.todayBrushCount == 1)
        #expect(vm.state.todayPrompt?.title == "Brush to continue your 2-day streak")
        #expect(vm.state.todayPrompt?.subtitle == "Keep the streak alive with today's next brush.")
        #expect(vm.state.todayPrompt?.buttonTitle == "Start Brushing")
    }

    @Test func mutedStatusMessageUpdatesWhenMuteCallbackFires() {
        let (manager, profile) = makeManagerWithProfile()
        var muteCallback: ((Bool) -> Void)?
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService(),
            onRegisterMuteCallback: { callback in muteCallback = callback }
        )

        vm.viewAppeared()
        muteCallback?(true)

        #expect(vm.state.isMuted == true)
        #expect(vm.state.statusMessages.contains(where: { $0.id == "muted" }))
    }

    @Test func onProfileDeletedCallbackInvoked() async {
        let (manager, profile) = makeManagerWithProfile()
        var deleteCalled = false
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService(),
            onProfileDeleted: { deleteCalled = true }
        )

        vm.editButtonTapped()
        // Simulate the child VM's delete flow
        vm.editProfileViewModel?.deleteConfirmed()
        // Yield to delay for an internal Task
        await Task.yield()
        #expect(deleteCalled == true)
        #expect(vm.state.profileWasDeleted == true)
    }
}
