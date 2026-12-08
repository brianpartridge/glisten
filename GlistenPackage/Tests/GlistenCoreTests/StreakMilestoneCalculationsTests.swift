//
//  StreakMilestoneCalculationsTests.swift
//  GlistenTests
//

import Foundation
import Testing
@testable import GlistenCore

struct StreakMilestoneCalculationsTests {
    // These events are never stored, so they need no real profile.
    private let profileID = UUID(-1)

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

    // MARK: - Record with a streak start, and Streak Keeper restores

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 2026-06-15 12:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_781_524_800)

    private func day(_ offset: Int) -> Date {
        Self.calendar.date(byAdding: .day, value: offset, to: Self.calendar.startOfDay(for: Self.now))!
    }

    private func record(_ milestone: Int, _ offset: Int) -> StreakMilestoneCalculations.Record {
        StreakMilestoneCalculations.Record(milestone: milestone, streakStart: day(offset))
    }

    @Test func recordFromAnEarlierStreakDoesNotCount() {
        // The record started on day -10. The current streak started on day -2.
        let evaluation = StreakMilestoneCalculations.evaluate(
            currentStreak: 3,
            currentStreakStart: day(-2),
            record: record(3, -10),
            calendar: Self.calendar
        )
        #expect(evaluation.milestone?.days == 3)
        #expect(evaluation.record == record(3, -2))
    }

    @Test func recordInsideTheCurrentStreakCounts() {
        let evaluation = StreakMilestoneCalculations.evaluate(
            currentStreak: 5,
            currentStreakStart: day(-4),
            record: record(3, -4),
            calendar: Self.calendar
        )
        #expect(evaluation.milestone == nil)
        #expect(evaluation.record == record(3, -4))
    }

    @Test func brokenStreakKeepsTheRecord() {
        let evaluation = StreakMilestoneCalculations.evaluate(
            currentStreak: 0,
            currentStreakStart: nil,
            record: record(30, -40),
            calendar: Self.calendar
        )
        #expect(evaluation.milestone == nil)
        #expect(evaluation.record == record(30, -40))
    }

    @Test func restoredStreakCountsItsMilestonesAsCelebrated() {
        let evaluation = StreakMilestoneCalculations.evaluate(
            currentStreak: 44,
            currentStreakStart: day(-44),
            record: record(3, -3),
            restoredStreakLength: 40,
            calendar: Self.calendar
        )
        #expect(evaluation.milestone == nil)
        #expect(evaluation.record == record(30, -44))
    }

    @Test func restoreThatReachesANewMilestoneShowsIt() {
        let evaluation = StreakMilestoneCalculations.evaluate(
            currentStreak: 9,
            currentStreakStart: day(-9),
            record: record(3, -3),
            restoredStreakLength: 5,
            calendar: Self.calendar
        )
        #expect(evaluation.milestone?.days == 7)
        #expect(evaluation.record == record(7, -9))
    }

    @Test func streakStartAndLatestRunStart() {
        func at(_ offset: Int, _ hour: Int) -> BrushingEvent {
            BrushingEvent(
                id: UUID(-1001),
                profileID: profileID,
                timestamp: Self.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day(offset))!
            )
        }
        var events = (-10 ... -3).flatMap { [at($0, 8), at($0, 20)] }
        #expect(StreakMilestoneCalculations.streakStart(
            events: events, referenceDate: Self.now, calendar: Self.calendar
        ) == nil)
        #expect(StreakMilestoneCalculations.latestRunStart(events: events, calendar: Self.calendar) == day(-10))

        events += [at(-1, 8), at(-1, 20), at(0, 8), at(0, 20)]
        #expect(StreakMilestoneCalculations.streakStart(
            events: events, referenceDate: Self.now, calendar: Self.calendar
        ) == day(-1))
        #expect(StreakMilestoneCalculations.latestRunStart(events: events, calendar: Self.calendar) == day(-1))
        #expect(StreakMilestoneCalculations.latestRunStart(events: [at(0, 8)], calendar: Self.calendar) == nil)
    }

    @Test func messageContainsStreakDays() {
        let msg = StreakMilestoneCalculations.message(for: 7)
        #expect(msg.contains("week"))
    }
}
