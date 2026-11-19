//
//  StreakMilestoneCalculationsTests.swift
//  GlistenTests
//

import Foundation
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

    // MARK: - Current streak and Streak Keeper rule

    @Test func recordFromABrokenStreakDoesNotBlockARebuiltStreak() {
        // The record is 7, but the streak is only 3, so the 7 is from an earlier streak.
        let result = StreakMilestoneCalculations.milestoneToShow(currentStreak: 3, lastCelebratedMilestone: 7)
        #expect(result?.days == 3)
        #expect(StreakMilestoneCalculations.celebratedMilestone(currentStreak: 1, lastCelebratedMilestone: 30) == 0)
    }

    @Test func recordAtTheStreakLengthStillCounts() {
        #expect(StreakMilestoneCalculations.milestoneToShow(currentStreak: 3, lastCelebratedMilestone: 3) == nil)
        #expect(StreakMilestoneCalculations.celebratedMilestone(currentStreak: 3, lastCelebratedMilestone: 3) == 3)
    }

    @Test func restoredStreakCountsItsMilestonesAsCelebrated() {
        let result = StreakMilestoneCalculations.milestoneToShow(
            currentStreak: 80,
            lastCelebratedMilestone: 0,
            restoredStreakLength: 79
        )
        #expect(result == nil)
        #expect(StreakMilestoneCalculations.celebratedMilestone(
            currentStreak: 80,
            lastCelebratedMilestone: 3,
            restoredStreakLength: 79
        ) == 30)
    }

    @Test func restoreThatReachesANewMilestoneShowsIt() {
        let result = StreakMilestoneCalculations.milestoneToShow(
            currentStreak: 7,
            lastCelebratedMilestone: 0,
            restoredStreakLength: 5
        )
        #expect(result?.days == 7)
    }

    @Test func restoredStreakLengthIsTheRunBeforeTheLatestKeeperDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_781_524_800)
        func at(_ offset: Int, _ hour: Int, keeper: Bool = false) -> BrushingEvent {
            let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
            return BrushingEvent(
                timestamp: calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!,
                isStreakKeeper: keeper
            )
        }
        var events = (-10 ... -3).flatMap { [at($0, 8), at($0, 20)] }
        #expect(StreakMilestoneCalculations.restoredStreakLength(
            events: events, referenceDate: now, calendar: calendar
        ) == 0)

        events += [at(-2, 8, keeper: true), at(-2, 20, keeper: true), at(-1, 8), at(-1, 20)]
        #expect(StreakMilestoneCalculations.restoredStreakLength(
            events: events, referenceDate: now, calendar: calendar
        ) == 8)
    }

    @Test func messageContainsStreakDays() {
        let msg = StreakMilestoneCalculations.message(for: 7)
        #expect(msg.contains("week"))
    }
}
