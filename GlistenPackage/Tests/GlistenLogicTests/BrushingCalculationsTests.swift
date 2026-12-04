//
//  BrushingCalculationsTests.swift
//  GlistenTests
//

import Testing
@testable import GlistenLogic

struct BrushingCalculationsTests {

    // MARK: - brushingProgress

    @Test func progressNoneState() {
        let result = BrushingCalculations.brushingProgress(state: .none, brushingDuration: 120)
        #expect(result == 0.0)
    }

    @Test func progressCountdownState() {
        let result = BrushingCalculations.brushingProgress(state: .countdown(remaining: 3), brushingDuration: 120)
        #expect(result == 0.0)
    }

    @Test func progressCompletedState() {
        let result = BrushingCalculations.brushingProgress(state: .completed, brushingDuration: 120)
        #expect(result == 1.0)
    }

    @Test func progressBrushingHalf() {
        let result = BrushingCalculations.brushingProgress(state: .brushing(elapsed: 60), brushingDuration: 120)
        #expect(abs(result - 0.5) < 0.001)
    }

    @Test func progressBrushingZero() {
        let result = BrushingCalculations.brushingProgress(state: .brushing(elapsed: 0), brushingDuration: 120)
        #expect(result == 0.0)
    }

    @Test func progressBrushingFull() {
        let result = BrushingCalculations.brushingProgress(state: .brushing(elapsed: 120), brushingDuration: 120)
        #expect(result == 1.0)
    }

    @Test func progressClampsBeyondDuration() {
        let result = BrushingCalculations.brushingProgress(state: .brushing(elapsed: 200), brushingDuration: 120)
        #expect(result == 1.0)
    }

    @Test func progressBrushingQuarter() {
        let result = BrushingCalculations.brushingProgress(state: .brushing(elapsed: 30), brushingDuration: 120)
        #expect(abs(result - 0.25) < 0.001)
    }

    // MARK: - formatTime

    @Test func formatTimeZero() {
        #expect(BrushingCalculations.formatTime(0) == "0:00")
    }

    @Test func formatTimeSingleDigitSeconds() {
        #expect(BrushingCalculations.formatTime(5) == "0:05")
    }

    @Test func formatTimeOneMinute() {
        #expect(BrushingCalculations.formatTime(60) == "1:00")
    }

    @Test func formatTimeTwoMinutes() {
        #expect(BrushingCalculations.formatTime(120) == "2:00")
    }

    @Test func formatTimeMinutesAndSeconds() {
        #expect(BrushingCalculations.formatTime(90) == "1:30")
    }

    @Test func formatTimePadsSeconds() {
        #expect(BrushingCalculations.formatTime(61) == "1:01")
    }

    @Test func formatTimeFractionalTruncates() {
        // Int(5.9) == 5
        #expect(BrushingCalculations.formatTime(5.9) == "0:05")
    }

    // MARK: - newMilestones

    @Test func noMilestonesAtStart() {
        let result = BrushingCalculations.newMilestones(elapsed: 0, brushingDuration: 120, alreadyReached: [])
        #expect(result.isEmpty)
    }

    @Test func quarterMilestone() {
        let result = BrushingCalculations.newMilestones(elapsed: 30, brushingDuration: 120, alreadyReached: [])
        #expect(result == [25])
    }

    @Test func halfMilestone() {
        let result = BrushingCalculations.newMilestones(elapsed: 60, brushingDuration: 120, alreadyReached: [25])
        #expect(result == [50])
    }

    @Test func threeQuarterMilestone() {
        let result = BrushingCalculations.newMilestones(elapsed: 90, brushingDuration: 120, alreadyReached: [25, 50])
        #expect(result == [75])
    }

    @Test func allMilestonesAtOnce() {
        let result = BrushingCalculations.newMilestones(elapsed: 100, brushingDuration: 120, alreadyReached: [])
        #expect(result == [25, 50, 75])
    }

    @Test func deduplicatesAlreadyReached() {
        let result = BrushingCalculations.newMilestones(elapsed: 100, brushingDuration: 120, alreadyReached: [25, 50])
        #expect(result == [75])
    }

    @Test func noNewMilestonesWhenAllReached() {
        let result = BrushingCalculations.newMilestones(elapsed: 100, brushingDuration: 120, alreadyReached: [25, 50, 75])
        #expect(result.isEmpty)
    }

    @Test func exactBoundary25() {
        // elapsed/duration == 0.25 exactly
        let result = BrushingCalculations.newMilestones(elapsed: 30, brushingDuration: 120, alreadyReached: [])
        #expect(result.contains(25))
    }
}
