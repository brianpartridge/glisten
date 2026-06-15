//
//  StreakMilestoneCalculationsTests.swift
//  GlistenTests
//

import Testing
@testable import GlistenCore

struct StreakMilestoneCalculationsTests {

    @Test func noMilestoneWhenStreakBelowThreshold() {
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 2, lastCelebratedMilestone: 0)
        #expect(result == nil)
    }

    @Test func showsThreeDayMilestone() {
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 3, lastCelebratedMilestone: 0)
        #expect(result != nil)
        #expect(result?.days == 3)
    }

    @Test func showsSevenDayMilestone() {
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 7, lastCelebratedMilestone: 3)
        #expect(result != nil)
        #expect(result?.days == 7)
    }

    @Test func showsFourteenDayMilestone() {
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 14, lastCelebratedMilestone: 7)
        #expect(result != nil)
        #expect(result?.days == 14)
    }

    @Test func showsThirtyDayMilestone() {
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 30, lastCelebratedMilestone: 14)
        #expect(result != nil)
        #expect(result?.days == 30)
    }

    @Test func doesNotRepeatAlreadyCelebratedMilestone() {
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 7, lastCelebratedMilestone: 7)
        #expect(result == nil)
    }

    @Test func streakBeyondMilestoneStillShowsHighest() {
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 50, lastCelebratedMilestone: 14)
        #expect(result?.days == 30)
    }

    @Test func noMilestoneForZeroStreak() {
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 0, lastCelebratedMilestone: 0)
        #expect(result == nil)
    }

    @Test func messageContainsStreakDays() {
        let msg = StreakMilestoneCalculations.message(for: 7)
        #expect(msg.contains("week"))
    }
}
