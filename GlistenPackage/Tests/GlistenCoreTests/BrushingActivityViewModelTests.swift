//
//  BrushingActivityViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import CoreGraphics
import Dependencies
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))
    try $0.bootstrapDatabase()
})
@MainActor
struct BrushingActivityViewModelTests {

    private func makeVM(
        profile: Profile = Profile(name: "Test", birthday: testBirthday, tintColor: .blue),
        manager: ProfileManager? = nil
    ) -> BrushingActivityViewModel {
        let mgr = manager ?? ProfileManager()
        if manager == nil { mgr.addProfile(profile) }
        return BrushingActivityViewModel(
            profileManager: mgr,
            profile: profile,
            photoService: FakePhotoService(),
            dismiss: {},
            brushingDuration: 5
        )
    }

    @Test func initialState() {
        let vm = makeVM()
        #expect(vm.state.brushingState == .none)
        #expect(vm.state.isPaused == false)
        #expect(vm.state.showConfetti == false)
        #expect(vm.backgroundImageData == nil)
    }

    @Test func brushingProgressAtNoneIsZero() {
        let vm = makeVM()
        #expect(vm.brushingProgress == 0.0)
    }

    @Test func stateReflectsProfileTintColor() {
        let profile = Profile(name: "Emma", birthday: testBirthday, tintColor: .pink)
        let vm = makeVM(profile: profile)
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
    }

    @Test func stateReflectsImageRevealStyle() {
        let profile = Profile(name: "Emma", birthday: testBirthday, imageRevealStyle: .fade)
        let vm = makeVM(profile: profile)
        #expect(vm.state.imageRevealStyle == .fade)
    }

    @Test func elapsedTimeFormatted() {
        let vm = makeVM()
        #expect(vm.elapsedTimeFormatted(elapsed: 65) == "1:05")
        #expect(vm.elapsedTimeFormatted(elapsed: 0) == "0:00")
    }

    @Test func remainingTimeFormatted() {
        let vm = makeVM()
        #expect(vm.remainingTimeFormatted(elapsed: 3) == "0:02")
    }

    @Test func progressFraction() {
        let vm = makeVM()
        #expect(vm.progressFraction(elapsed: 0) == 0.0)
        #expect(vm.progressFraction(elapsed: vm.brushingDuration) == 1.0)
        #expect(vm.progressFraction(elapsed: vm.brushingDuration * 2) == 1.0)
    }

    @Test func completedImageTappedZoomsWhenImageRevealed() {
        let vm = makeVM()
        vm.state.imagePresentation = .scaledFullScreenImage
        vm.completedImageTapped()
        #expect(vm.state.imagePresentation == .zoomedFullImage)
    }

    @Test func completedImageTappedDoesNothingBeforeImageRevealed() {
        let vm = makeVM()
        vm.completedImageTapped()
        #expect(vm.state.imagePresentation == .scaledFullScreenGrid)
    }

    @Test func leavingCompletedResetsZoom() {
        let vm = makeVM()
        vm.state.imagePresentation = .zoomedFullImage
        vm.state.scale = 2.0
        vm.state.offset = CGSize(width: 10, height: 10)
        vm.handleBrushingStateChange(oldValue: .completed, newValue: .none)
        #expect(vm.state.imagePresentation == .scaledFullScreenGrid)
        #expect(vm.state.scale == 1.0)
        #expect(vm.state.offset == .zero)
    }

    @Test func handleBrushingStateChangeToCompletedSavesEvent() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(manager.events(for: profile.id).count == 1)
    }

    @Test func completionNoStreakMessageForFirstBrushOfDay() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(vm.state.completionStreakMessage == nil)
        #expect(vm.state.isDayComplete == false)
    }

    @Test func completionShowsDayCompleteWhenGoalMetNoStreak() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: testNow.addingTimeInterval(-60)))
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(vm.state.isDayComplete == true)
        #expect(vm.state.completionStreakMessage == nil)
    }

    @Test func completionEarnsAtLeastOneToken() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(manager.tokenBalance(for: profile.id) >= 1)
        #expect(vm.state.tokensEarnedThisSession >= 1)
    }

    @Test func completionTransitionsToRevealedImageForDefaultStyle() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(vm.state.imagePresentation == .scaledFullScreenImage)
    }

    @Test(arguments: ImageRevealStyle.allCases)
    func completionTransitionsToRevealedImageForEveryStyle(style: ImageRevealStyle) {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday, imageRevealStyle: style)
        manager.addProfile(profile)
        let vm = makeVM(profile: profile, manager: manager)

        // Every reveal is complete at progress 1, so no style waits for a view callback.
        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)
        #expect(vm.state.imagePresentation == .scaledFullScreenImage)

        // A second completion does not save again or change the presentation.
        vm.handleBrushingStateChange(oldValue: .completed, newValue: .completed)
        #expect(manager.events(for: profile.id).count == 1)
        #expect(vm.state.imagePresentation == .scaledFullScreenImage)
    }

    @Test func completionCardCenteredFiresConfetti() {
        let vm = makeVM()
        vm.completionCardCentered(at: CGPoint(x: 100, y: 200))
        #expect(vm.state.showConfetti == true)
        #expect(vm.state.emojiCenter == CGPoint(x: 100, y: 200))
    }

    @Test func summaryItemsIncludeTokensOnFirstBrush() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        let items = vm.state.completionSummaryItems
        #expect(items.count == 1)
        #expect(items.first?.id == "tokens")
        #expect(items.first?.text == "+1 token")
        #expect(items.first?.tone == .token)
    }

    @Test func summaryItemsIncludeDayCompleteAndStreakWhenApplicable() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let yesterday = cal.date(byAdding: .day, value: -1, to: testNow)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: testNow.addingTimeInterval(-60)))
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        let items = vm.state.completionSummaryItems
        try #require(items.map(\.id) == ["tokens", "dayComplete", "streak"])
        #expect(items[0].text == "+3 tokens")
        #expect(items[2].text == "2-day streak!")
    }

    @Test func leavingCompletedHidesSummaryCard() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)
        vm.handleBrushingStateChange(oldValue: .completed, newValue: .none)

        #expect(vm.state.imagePresentation == .scaledFullScreenGrid)
        #expect(vm.state.showConfetti == false)
    }

    @Test func completionEarnsFullBonusOnDailyGoalWithStreak() {
        let manager = ProfileManager()
        let cal = testCalendar
        let yesterday = cal.date(byAdding: .day, value: -1, to: testNow)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: testNow.addingTimeInterval(-60)))
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        // 2nd brush completes the daily goal with an active streak: brush + goal + streak = 3 tokens
        #expect(manager.tokenBalance(for: profile.id) == 3)
    }

    @Test func completionShowsStreakMessageWhenStreakExtended() {
        let manager = ProfileManager()
        let cal = testCalendar
        let yesterday = cal.date(byAdding: .day, value: -1, to: testNow)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: testNow.addingTimeInterval(-60)))
        let vm = makeVM(profile: profile, manager: manager)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(vm.state.isDayComplete == true)
        #expect(vm.state.completionStreakMessage == "2-day streak!")
    }
}
