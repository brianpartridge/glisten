//
//  BrushingActivityViewModelTimerTests.swift
//  GlistenTests
//

import Clocks
import ConcurrencyExtras
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

/// A fixed "now" for brush tests. It is a whole number of seconds, so date math is exact.
let brushTestNow = Date(timeIntervalSinceReferenceDate: 816_000_000)

let brushTestCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// A deterministic random number generator (SplitMix64) for the brush seed.
struct FakeRandomNumberGenerator: RandomNumberGenerator, Sendable {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// Drives the brush timer in tests. Moves the test clock and the date dependency together,
/// in 0.1 s steps, which is the interval of the brush timer.
final class BrushTime: Sendable {
    let clock = TestClock()
    private let elapsedMilliseconds = LockIsolated(0)

    var now: Date {
        brushTestNow.addingTimeInterval(Double(elapsedMilliseconds.value) / 1_000)
    }

    func advance(seconds: Double) async {
        let steps = Int((seconds * 10).rounded())
        for _ in 0..<steps {
            elapsedMilliseconds.withValue { $0 += 100 }
            await clock.advance(by: .milliseconds(100))
        }
    }
}

// The suite does not set `date` or `continuousClock`. Each view model captures them from
// `BrushTime` at init. A value set here would override the captured value inside the timer task.
@Suite(.serialized, .dependencies {
    $0.calendar = brushTestCalendar
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(FakeRandomNumberGenerator(state: 0))
    try $0.bootstrapDatabase()
})
@MainActor
struct BrushingActivityViewModelTimerTests {
    private func makeVM(
        time: BrushTime,
        manager: ProfileManager? = nil,
        profile: Profile = Profile(name: "Test"),
        soundManager: FakeSoundManager? = nil,
        onBrushingCompleted: (() -> Void)? = nil,
        onSetIdleTimerDisabled: ((Bool) -> Void)? = nil,
        onObserveBackground: ((@escaping @MainActor () -> Void) -> Any?)? = nil
    ) -> BrushingActivityViewModel {
        let mgr = manager ?? ProfileManager()
        if manager == nil { mgr.addProfile(profile) }
        return withDependencies {
            $0.continuousClock = time.clock
            $0.date = DateGenerator { time.now }
        } operation: {
            BrushingActivityViewModel(
                profileManager: mgr,
                profile: profile,
                photoService: FakePhotoService(),
                dismiss: {},
                onBrushingCompleted: onBrushingCompleted,
                soundManager: soundManager,
                onSetIdleTimerDisabled: onSetIdleTimerDisabled,
                onObserveBackground: onObserveBackground,
                onRemoveBackgroundObserver: { _ in },
                brushingDuration: 5
            )
        }
    }

    @Test func countdownShowsThreeTwoOneThenBrushing() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let sounds = FakeSoundManager()
            let vm = makeVM(time: time, soundManager: sounds)

            vm.viewAppeared()
            #expect(vm.state.brushingState == .countdown(remaining: 3))
            #expect(vm.state.timeline.isStarted == false)

            await time.advance(seconds: 1)
            #expect(vm.state.brushingState == .countdown(remaining: 2))

            await time.advance(seconds: 1)
            #expect(vm.state.brushingState == .countdown(remaining: 1))

            await time.advance(seconds: 1)
            #expect(vm.state.brushingState == .brushing(elapsed: 0))
            #expect(sounds.playedSounds == [.countdownTick, .countdownTick, .countdownTick, .brushingStart])
            #expect(sounds.calls.contains(.startBackgroundMusic))
            #expect(vm.state.timeline.isStarted)

            vm.viewDisappeared()
        }
    }

    @Test func elapsedMovesWithTheClock() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let vm = makeVM(time: time)

            vm.viewAppeared()
            await time.advance(seconds: 3)
            await time.advance(seconds: 1)
            #expect(vm.state.brushingState == .brushing(elapsed: 1))
            #expect(vm.brushingProgress == 0.2)
            #expect(vm.state.timeline.progress(at: time.now) == 0.2)

            await time.advance(seconds: 1)
            #expect(vm.state.brushingState == .brushing(elapsed: 2))

            vm.viewDisappeared()
        }
    }

    @Test func eachCueFiresOneTime() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let sounds = FakeSoundManager()
            let vm = makeVM(time: time, soundManager: sounds)

            vm.viewAppeared()
            await time.advance(seconds: 3)

            await time.advance(seconds: 1.2)
            #expect(!sounds.playedSounds.contains(.quarterComplete))
            await time.advance(seconds: 0.1)
            #expect(sounds.playedSounds.filter { $0 == .quarterComplete }.count == 1)

            await time.advance(seconds: 3.6)
            if case .brushing = vm.state.brushingState {} else {
                Issue.record("Expected .brushing, got \(vm.state.brushingState)")
            }
            #expect(sounds.playedSounds == [
                .countdownTick, .countdownTick, .countdownTick, .brushingStart,
                .quarterComplete, .halfComplete, .threeQuarterComplete
            ])

            vm.viewDisappeared()
        }
    }

    @Test func pauseStopsProgressAndResumeContinues() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let sounds = FakeSoundManager()
            var idleTimerValues: [Bool] = []
            let vm = makeVM(time: time, soundManager: sounds, onSetIdleTimerDisabled: { idleTimerValues.append($0) })

            vm.viewAppeared()
            await time.advance(seconds: 3)
            await time.advance(seconds: 1)

            vm.pauseButtonTapped()
            #expect(vm.state.isPaused)
            #expect(vm.state.timeline.isPaused)
            #expect(sounds.calls.last == .pauseBackgroundMusic)
            #expect(idleTimerValues.last == false)

            await time.advance(seconds: 2)
            #expect(vm.state.brushingState == .brushing(elapsed: 1))
            #expect(vm.state.timeline.elapsed(at: time.now) == 1)

            vm.pauseButtonTapped()
            #expect(vm.state.isPaused == false)
            #expect(vm.state.timeline.isPaused == false)
            #expect(sounds.calls.last == .resumeBackgroundMusic)
            #expect(idleTimerValues.last == true)

            await time.advance(seconds: 1)
            #expect(vm.state.brushingState == .brushing(elapsed: 2))

            vm.pauseButtonTapped()
            await time.advance(seconds: 5)
            vm.pauseButtonTapped()
            await time.advance(seconds: 1)
            #expect(vm.state.brushingState == .brushing(elapsed: 3))

            vm.viewDisappeared()
        }
    }

    @Test func pauseDuringCountdownDoesNothing() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let vm = makeVM(time: time)

            vm.viewAppeared()
            vm.pauseButtonTapped()
            #expect(vm.state.isPaused == false)

            await time.advance(seconds: 3)
            #expect(vm.state.brushingState == .brushing(elapsed: 0))

            vm.viewDisappeared()
        }
    }

    @Test func resignActivePausesTheBrush() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            var resignActive: (@MainActor () -> Void)?
            let vm = makeVM(time: time, onObserveBackground: { handler in
                resignActive = handler
                return "observer"
            })

            vm.viewAppeared()
            await time.advance(seconds: 3)
            await time.advance(seconds: 1)
            resignActive?()
            #expect(vm.state.isPaused)

            await time.advance(seconds: 2)
            #expect(vm.state.brushingState == .brushing(elapsed: 1))

            resignActive?()
            #expect(vm.state.isPaused)

            vm.viewDisappeared()
        }
    }

    @Test func completionAtTheDurationSavesOneEventAndCreditsTokens() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let sounds = FakeSoundManager()
            let manager = ProfileManager()
            let profile = Profile(name: "Test")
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
            await time.advance(seconds: 4)
            #expect(vm.state.brushingState == .brushing(elapsed: 4))
            #expect(manager.events(for: profile.id).isEmpty)

            await time.advance(seconds: 1)
            #expect(vm.state.brushingState == .completed)
            #expect(vm.brushingProgress == 1)
            #expect(vm.state.imagePresentation == .scaledFullScreenImage)
            #expect(sounds.playedSounds.last == .completed)
            #expect(sounds.calls.contains(.stopBackgroundMusic))

            let events = manager.events(for: profile.id)
            #expect(events.count == 1)
            #expect(events.first?.timestamp == time.now)
            #expect(manager.tokenBalance(for: profile.id) == 1)
            #expect(vm.state.tokensEarnedThisSession == 1)
            #expect(completedCount == 1)

            // The view still forwards state changes; that must not save a second event.
            vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)
            await time.advance(seconds: 5)
            #expect(manager.events(for: profile.id).count == 1)
            #expect(completedCount == 1)
            #expect(sounds.playedSounds.filter { $0 == .completed }.count == 1)

            vm.viewDisappeared()
        }
    }

    @Test func flipCompletionRevealsTheImageOneTimeWithoutAViewCallback() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let manager = ProfileManager()
            let profile = Profile(name: "Test", imageRevealStyle: .flip)
            manager.addProfile(profile)
            var completedCount = 0
            let vm = makeVM(
                time: time,
                manager: manager,
                profile: profile,
                onBrushingCompleted: { completedCount += 1 }
            )

            vm.viewAppeared()
            await time.advance(seconds: 3)
            await time.advance(seconds: 5)

            #expect(vm.state.brushingState == .completed)
            #expect(vm.state.imagePresentation == .scaledFullScreenImage)
            #expect(completedCount == 1)
            #expect(manager.events(for: profile.id).count == 1)

            await time.advance(seconds: 5)
            #expect(completedCount == 1)
            #expect(manager.events(for: profile.id).count == 1)

            vm.viewDisappeared()
        }
    }

    @Test func viewDisappearedStopsTheTimer() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let vm = makeVM(time: time)

            vm.viewAppeared()
            await time.advance(seconds: 3)
            await time.advance(seconds: 1)
            vm.viewDisappeared()

            await time.advance(seconds: 10)
            #expect(vm.state.brushingState == .brushing(elapsed: 1))
        }
    }

    @Test func viewDisappearedDuringCountdownStopsTheCountdown() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let vm = makeVM(time: time)

            vm.viewAppeared()
            await time.advance(seconds: 1)
            vm.viewDisappeared()

            await time.advance(seconds: 5)
            #expect(vm.state.brushingState == .countdown(remaining: 2))
        }
    }

    @Test func timerTaskDoesNotKeepTheViewModelAlive() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            weak var weakVM: BrushingActivityViewModel?
            do {
                let vm = makeVM(time: time)
                weakVM = vm
                vm.viewAppeared()
                await time.advance(seconds: 3)
                await time.advance(seconds: 1)
            }
            await time.advance(seconds: 0.1)
            #expect(weakVM == nil)
        }
    }

    @Test func seedIsSetOneTimeWhenTheBrushStarts() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let vm = makeVM(time: time)
            #expect(vm.state.seed == 0)

            vm.viewAppeared()
            var generator = FakeRandomNumberGenerator(state: 0)
            let expected = UInt64.random(in: .min ... .max, using: &generator)
            #expect(vm.state.seed == expected)

            await time.advance(seconds: 5)
            #expect(vm.state.seed == expected)

            vm.viewDisappeared()
        }
    }

    @Test func timelineUsesTheBrushDuration() {
        let vm = makeVM(time: BrushTime())
        #expect(vm.state.timeline.duration == 5)
        #expect(vm.state.timeline.isStarted == false)
    }
}
