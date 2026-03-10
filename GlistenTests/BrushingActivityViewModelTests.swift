//
//  BrushingActivityViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import CoreGraphics
@testable import Glisten

@MainActor
struct BrushingActivityViewModelTests {

    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeVM(
        profile: Profile = Profile(name: "Test", tintColor: .blue),
        manager: ProfileManager? = nil
    ) -> BrushingActivityViewModel {
        let mgr = manager ?? ProfileManager(userDefaults: makeDefaults())
        if manager == nil { mgr.addProfile(profile) }
        return BrushingActivityViewModel(
            profileManager: mgr,
            profile: profile,
            photoService: PhotoService(),
            dismiss: {}
        )
    }

    @Test func initialState() {
        let vm = makeVM()
        #expect(vm.state.brushingState == .none)
        #expect(vm.state.isPaused == false)
        #expect(vm.state.showConfetti == false)
        #expect(vm.backgroundImage == nil)
    }

    @Test func brushingProgressAtNoneIsZero() {
        let vm = makeVM()
        #expect(vm.brushingProgress == 0.0)
    }

    @Test func stateReflectsProfileTintColor() {
        let profile = Profile(name: "Emma", tintColor: .pink)
        let vm = makeVM(profile: profile)
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
    }

    @Test func stateReflectsImageRevealStyle() {
        let profile = Profile(name: "Emma", imageRevealStyle: .fade)
        let vm = makeVM(profile: profile)
        #expect(vm.state.imageRevealStyle == .fade)
    }

    @Test func completedImageTappedDoesNothingWhenNotCompleted() {
        let vm = makeVM()
        vm.completedImageTapped()
        #expect(vm.state.showingFullImage == false)
    }

    @Test func completedImageTappedShowsFullImageWhenCompleted() {
        let vm = makeVM()
        vm.state.brushingState = .completed
        vm.completedImageTapped()
        #expect(vm.state.showingFullImage == true)
    }

    @Test func handleBrushingStateChangeToCompletedSavesEvent() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        let profile = Profile(name: "Test")
        manager.addProfile(profile)

        var completedCalled = false
        let vm = BrushingActivityViewModel(
            profileManager: manager,
            profile: profile,
            photoService: PhotoService(),
            dismiss: {},
            onBrushingCompleted: { completedCalled = true }
        )

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)
        #expect(completedCalled == true)
        // Profile should have a new brushing event
        let updated = manager.getProfile(by: profile.id)
        #expect(updated?.brushingEvents.count == 1)
    }

    @Test func handleFullImageChangeResetsZoom() {
        let vm = makeVM()
        vm.state.scale = 2.0
        vm.state.offset = CGSize(width: 100, height: 100)
        vm.handleFullImageChange(newValue: false)
        #expect(vm.state.scale == 1.0)
        #expect(vm.state.offset == .zero)
    }

    @Test func elapsedTimeFormatted() {
        let vm = makeVM()
        #expect(vm.elapsedTimeFormatted(elapsed: 65) == "1:05")
        #expect(vm.elapsedTimeFormatted(elapsed: 0) == "0:00")
    }

    @Test func remainingTimeFormatted() {
        let vm = makeVM()
        // In simulator, brushingDuration = 5
        #expect(vm.remainingTimeFormatted(elapsed: 3) == "0:02")
    }

    @Test func progressFraction() {
        let vm = makeVM()
        #expect(vm.progressFraction(elapsed: 0) == 0.0)
        #expect(vm.progressFraction(elapsed: vm.brushingDuration) == 1.0)
        #expect(vm.progressFraction(elapsed: vm.brushingDuration * 2) == 1.0) // Clamped
    }
}
