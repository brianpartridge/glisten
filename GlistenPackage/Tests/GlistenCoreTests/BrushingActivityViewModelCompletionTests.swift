//
//  BrushingActivityViewModelCompletionTests.swift
//  GlistenTests
//

import ConcurrencyExtras
import Foundation
import Testing
@testable import GlistenCore

/// The brush duration can end between two timer ticks. A pause in that gap must complete the
/// brush, not freeze it at the full duration.
extension BrushingActivityViewModelTimerTests {
    @Test func pauseAfterTheDurationBeforeTheLastTickCompletes() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let sounds = FakeSoundManager()
            let manager = ProfileManager()
            let profile = Profile(name: "Test", birthday: testBirthday, imageRevealStyle: .flip)
            manager.addProfile(profile)
            var completedCount = 0
            let vm = makeVM(
                time: time,
                manager: manager,
                profile: profile,
                soundManager: sounds,
                onBrushingCompleted: { completedCount += 1 }
            )

            vm.viewAppeared()
            await time.advance(seconds: 3)
            await time.advance(seconds: 4.9)
            time.advanceDateOnly(seconds: 0.05)
            vm.pauseButtonTapped()
            guard case .brushing(let pausedElapsed) = vm.state.brushingState else {
                Issue.record("Expected .brushing, got \(vm.state.brushingState)")
                return
            }
            #expect(abs(pausedElapsed - 4.95) < 0.001)
            #expect(vm.state.isPaused)
            vm.pauseButtonTapped()

            time.advanceDateOnly(seconds: 0.5)
            vm.pauseButtonTapped()

            #expect(vm.state.brushingState == .completed)
            #expect(vm.state.isPaused == false)
            #expect(manager.events(for: profile.id).count == 1)
            #expect(manager.tokenBalance(for: profile.id) == 1)
            #expect(completedCount == 1)
            #expect(sounds.playedSounds.last == .completed)
            #expect(sounds.calls.last == .playSound(.completed))

            await time.advance(seconds: 1)
            #expect(manager.events(for: profile.id).count == 1)
            #expect(sounds.playedSounds.filter { $0 == .completed }.count == 1)

            vm.viewDisappeared()
        }
    }

    @Test func resignActiveAfterTheDurationBeforeTheLastTickCompletes() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let manager = ProfileManager()
            let profile = Profile(name: "Test", birthday: testBirthday)
            manager.addProfile(profile)
            var resignActive: (@MainActor () -> Void)?
            let vm = makeVM(time: time, manager: manager, profile: profile, onObserveBackground: { handler in
                resignActive = handler
                return "observer"
            })

            vm.viewAppeared()
            await time.advance(seconds: 3)
            await time.advance(seconds: 4.9)
            time.advanceDateOnly(seconds: 0.5)
            resignActive?()

            #expect(vm.state.brushingState == .completed)
            #expect(vm.state.isPaused == false)
            #expect(manager.events(for: profile.id).count == 1)
            #expect(manager.tokenBalance(for: profile.id) == 1)
            #expect(vm.state.tokensEarnedThisSession == 1)

            vm.viewDisappeared()
        }
    }
}
