//
//  BrushingTimelineTests.swift
//  GlistenTests
//

import Foundation
import Testing
@testable import GlistenLogic

struct BrushingTimelineTests {
    private let startDate = Date(timeIntervalSinceReferenceDate: 816_000_000)

    private func at(_ seconds: TimeInterval) -> Date {
        startDate.addingTimeInterval(seconds)
    }

    @Test func notStartedHasZeroElapsedAndProgress() {
        let timeline = BrushingTimeline(duration: 120)
        #expect(timeline.isStarted == false)
        #expect(timeline.isPaused == false)
        #expect(timeline.elapsed(at: at(50)) == 0)
        #expect(timeline.progress(at: at(50)) == 0)
        #expect(timeline.isComplete(at: at(500)) == false)
    }

    @Test func elapsedMovesWithTheDate() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(0))
        #expect(timeline.isStarted)
        #expect(timeline.elapsed(at: at(0)) == 0)
        #expect(timeline.elapsed(at: at(30)) == 30)
        #expect(timeline.progress(at: at(30)) == 0.25)
        #expect(timeline.progress(at: at(60)) == 0.5)
    }

    @Test func queryBeforeTheStartIsZero() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(10))
        #expect(timeline.elapsed(at: at(5)) == 0)
        #expect(timeline.progress(at: at(5)) == 0)
    }

    @Test func queryAfterTheEndIsClamped() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(0))
        #expect(timeline.elapsed(at: at(120)) == 120)
        #expect(timeline.elapsed(at: at(500)) == 120)
        #expect(timeline.progress(at: at(500)) == 1)
        #expect(timeline.isComplete(at: at(119)) == false)
        #expect(timeline.isComplete(at: at(120)))
        #expect(timeline.isComplete(at: at(500)))
    }

    @Test func pauseFreezesElapsed() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(0))
        timeline.pause(at: at(20))
        #expect(timeline.isPaused)
        #expect(timeline.elapsed(at: at(20)) == 20)
        #expect(timeline.elapsed(at: at(90)) == 20)
        #expect(timeline.isComplete(at: at(1_000)) == false)
    }

    @Test func resumeContinuesFromThePausedElapsed() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(0))
        timeline.pause(at: at(20))
        timeline.resume(at: at(50))
        #expect(timeline.isPaused == false)
        #expect(timeline.elapsed(at: at(50)) == 20)
        #expect(timeline.elapsed(at: at(60)) == 30)
    }

    @Test func pauseAndResumeMoreThanOneTime() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(0))
        timeline.pause(at: at(10))
        timeline.resume(at: at(15))
        timeline.pause(at: at(35))
        #expect(timeline.elapsed(at: at(40)) == 30)
        timeline.resume(at: at(100))
        timeline.pause(at: at(130))
        #expect(timeline.elapsed(at: at(200)) == 60)
        timeline.resume(at: at(300))
        #expect(timeline.elapsed(at: at(330)) == 90)
        #expect(timeline.progress(at: at(330)) == 0.75)
        #expect(timeline.isComplete(at: at(359)) == false)
        #expect(timeline.isComplete(at: at(360)))
        #expect(timeline.elapsed(at: at(1_000)) == 120)
    }

    @Test func pauseTwiceKeepsTheFirstPause() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(0))
        timeline.pause(at: at(10))
        timeline.pause(at: at(40))
        #expect(timeline.elapsed(at: at(50)) == 10)
    }

    @Test func resumeWithoutPauseHasNoEffect() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(0))
        timeline.resume(at: at(30))
        #expect(timeline.elapsed(at: at(40)) == 40)
    }

    @Test func pauseAndResumeBeforeTheStartHaveNoEffect() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.pause(at: at(0))
        timeline.resume(at: at(5))
        #expect(timeline.isStarted == false)
        #expect(timeline.isPaused == false)
        #expect(timeline == BrushingTimeline(duration: 120))
    }

    @Test func pauseAtAnEarlierDateThanTheStartAddsNothing() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(10))
        timeline.pause(at: at(5))
        #expect(timeline.elapsed(at: at(100)) == 0)
    }

    @Test func startAgainResetsTheTimeline() {
        var timeline = BrushingTimeline(duration: 120)
        timeline.start(at: at(0))
        timeline.pause(at: at(40))
        timeline.start(at: at(100))
        #expect(timeline.isPaused == false)
        #expect(timeline.elapsed(at: at(110)) == 10)
    }

    @Test func zeroDurationIsCompleteAtTheStart() {
        var timeline = BrushingTimeline(duration: 0)
        #expect(timeline.progress(at: at(0)) == 0)
        timeline.start(at: at(0))
        #expect(timeline.progress(at: at(0)) == 1)
        #expect(timeline.isComplete(at: at(0)))
    }
}
