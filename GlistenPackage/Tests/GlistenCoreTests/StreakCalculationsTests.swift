//
//  StreakCalculationsTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

struct StreakCalculationsTests {
    // These events are never stored, so they need no real profile.
    private let profileID = UUID(-1)

    private let calendar = testCalendar

    private func date(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func eventsOnDay(year: Int, month: Int, day: Int, count: Int = 2) -> [BrushingEvent] {
        (0..<count).map { i in
            BrushingEvent(
                id: UUID(-(((year % 100) * 10_000 + month * 100 + day) * 10 + i)),
                profileID: profileID,
                timestamp: date(year: year, month: month, day: day, hour: 8 + i * 12)
            )
        }
    }

    // MARK: - brushCountForDay

    @Test func brushCountForDayEmpty() {
        let day = date(year: 2026, month: 3, day: 17)
        #expect(StreakCalculations.brushCountForDay(day, events: [], calendar: calendar) == 0)
    }

    @Test func brushCountForDayCountsOnlyMatchingDay() {
        let day = date(year: 2026, month: 3, day: 17)
        let events = [
            BrushingEvent(id: UUID(-1002), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 17, hour: 8)),
            BrushingEvent(id: UUID(-1003), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 17, hour: 20)),
            BrushingEvent(id: UUID(-1004), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 16, hour: 8))
        ]
        #expect(StreakCalculations.brushCountForDay(day, events: events, calendar: calendar) == 2)
    }

    // MARK: - isDayComplete

    @Test func isDayCompleteRequiresTwoBrushings() {
        let day = date(year: 2026, month: 3, day: 17)
        let oneEvent = [BrushingEvent(id: UUID(-1005), profileID: profileID, timestamp: day)]
        #expect(StreakCalculations.isDayComplete(day, events: oneEvent, calendar: calendar) == false)

        let twoEvents = eventsOnDay(year: 2026, month: 3, day: 17)
        #expect(StreakCalculations.isDayComplete(day, events: twoEvents, calendar: calendar) == true)
    }

    // MARK: - currentStreak

    @Test func currentStreakEmptyEvents() {
        let streak = StreakCalculations.currentStreak(from: [], referenceDate: testNow, calendar: calendar)
        #expect(streak == 0)
    }

    @Test func currentStreakSingleBrushTodayIsNotComplete() {
        let today = date(year: 2026, month: 3, day: 17)
        let events = [BrushingEvent(id: UUID(-1006), profileID: profileID, timestamp: today)]
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: today, calendar: calendar)
        #expect(streak == 0)
    }

    @Test func currentStreakCompletedToday() {
        let today = date(year: 2026, month: 3, day: 17)
        let events = eventsOnDay(year: 2026, month: 3, day: 17)
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: today, calendar: calendar)
        #expect(streak == 1)
    }

    @Test func currentStreakCompletedTodayAndYesterday() {
        let today = date(year: 2026, month: 3, day: 17)
        let events = eventsOnDay(year: 2026, month: 3, day: 17) + eventsOnDay(year: 2026, month: 3, day: 16)
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: today, calendar: calendar)
        #expect(streak == 2)
    }

    @Test func currentStreakGracePeriodWhenTodayIncomplete() {
        let today = date(year: 2026, month: 3, day: 17)
        // Yesterday and day before complete, today not yet
        let events = eventsOnDay(year: 2026, month: 3, day: 16) + eventsOnDay(year: 2026, month: 3, day: 15)
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: today, calendar: calendar)
        #expect(streak == 2)
    }

    @Test func currentStreakBrokenWhenNeitherTodayNorYesterdayComplete() {
        let today = date(year: 2026, month: 3, day: 17)
        let events = eventsOnDay(year: 2026, month: 3, day: 14)
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: today, calendar: calendar)
        #expect(streak == 0)
    }

    @Test func currentStreakGapInMiddleOnlyCountsConsecutive() {
        let today = date(year: 2026, month: 3, day: 17)
        // Today and yesterday complete, skip March 15, March 14 complete
        let events = eventsOnDay(year: 2026, month: 3, day: 17)
            + eventsOnDay(year: 2026, month: 3, day: 16)
            + eventsOnDay(year: 2026, month: 3, day: 14)
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: today, calendar: calendar)
        #expect(streak == 2)
    }

    @Test func currentStreakLongRun() {
        let today = date(year: 2026, month: 3, day: 17)
        var events: [BrushingEvent] = []
        for dayOffset in 0..<10 {
            let day = calendar.date(byAdding: .day, value: -dayOffset, to: today)!
            let components = calendar.dateComponents([.year, .month, .day], from: day)
            events += eventsOnDay(year: components.year!, month: components.month!, day: components.day!)
        }
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: today, calendar: calendar)
        #expect(streak == 10)
    }

    // MARK: - longestStreak

    @Test func longestStreakEmpty() {
        #expect(StreakCalculations.longestStreak(from: [], calendar: calendar) == 0)
    }

    @Test func longestStreakSingleCompleteDay() {
        let events = eventsOnDay(year: 2026, month: 3, day: 10)
        #expect(StreakCalculations.longestStreak(from: events, calendar: calendar) == 1)
    }

    @Test func longestStreakFindsHistoricalBest() {
        // Old streak of 4 days (March 1-4), recent streak of 2 days (March 16-17)
        var events: [BrushingEvent] = []
        for day in 1...4 {
            events += eventsOnDay(year: 2026, month: 3, day: day)
        }
        events += eventsOnDay(year: 2026, month: 3, day: 16)
        events += eventsOnDay(year: 2026, month: 3, day: 17)

        #expect(StreakCalculations.longestStreak(from: events, calendar: calendar) == 4)
    }

    @Test func longestStreakSingleBrushPerDayDoesNotCount() {
        // Three consecutive days but only 1 brush each — not complete
        let events = [
            BrushingEvent(id: UUID(-1007), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 15)),
            BrushingEvent(id: UUID(-1008), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 16)),
            BrushingEvent(id: UUID(-1009), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 17))
        ]
        #expect(StreakCalculations.longestStreak(from: events, calendar: calendar) == 0)
    }

    // MARK: - todayBrushCount

    @Test func todayBrushCountEmpty() {
        let today = date(year: 2026, month: 3, day: 17)
        #expect(StreakCalculations.todayBrushCount(from: [], referenceDate: today, calendar: calendar) == 0)
    }

    @Test func todayBrushCountMatchesDay() {
        let today = date(year: 2026, month: 3, day: 17)
        let events = [
            BrushingEvent(id: UUID(-1010), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 17, hour: 8)),
            BrushingEvent(id: UUID(-1011), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 17, hour: 20)),
            BrushingEvent(id: UUID(-1012), profileID: profileID, timestamp: date(year: 2026, month: 3, day: 16, hour: 8))
        ]
        #expect(StreakCalculations.todayBrushCount(from: events, referenceDate: today, calendar: calendar) == 2)
    }
}
