//
//  EventGroupingTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

struct EventGroupingTests {

    @Test func emptyEvents() {
        let sorted = EventGrouping.sortedDescending([])
        #expect(sorted.isEmpty)

        let grouped = EventGrouping.groupedByMonth([], calendar: testCalendar)
        #expect(grouped.isEmpty)
    }

    @Test func sortOrderNewestFirst() throws {
        let now = testNow
        let old = now.addingTimeInterval(-86400)
        let events = [
            BrushingEvent(timestamp: old),
            BrushingEvent(timestamp: now),
        ]
        let sorted = EventGrouping.sortedDescending(events)
        try #require(sorted.count == 2)
        #expect(sorted[0].timestamp > sorted[1].timestamp)
    }

    @Test func sameMonthGrouping() throws {
        let cal = testCalendar
        let day1 = cal.date(from: DateComponents(year: 2025, month: 3, day: 1))!
        let day2 = cal.date(from: DateComponents(year: 2025, month: 3, day: 15))!
        let events = [
            BrushingEvent(timestamp: day1),
            BrushingEvent(timestamp: day2),
        ]
        let grouped = EventGrouping.groupedByMonth(events, calendar: testCalendar)
        try #require(grouped.count == 1)
        #expect(grouped[0].0 == "March 2025")
        #expect(grouped[0].1.count == 2)
    }

    @Test func crossMonthSorting() throws {
        let cal = testCalendar
        let jan = cal.date(from: DateComponents(year: 2025, month: 1, day: 10))!
        let mar = cal.date(from: DateComponents(year: 2025, month: 3, day: 10))!
        let events = [
            BrushingEvent(timestamp: jan),
            BrushingEvent(timestamp: mar),
        ]
        let grouped = EventGrouping.groupedByMonth(events, calendar: testCalendar)
        try #require(grouped.count == 2)
        // Newest month first
        #expect(grouped[0].0 == "March 2025")
        #expect(grouped[1].0 == "January 2025")
    }

    @Test(arguments: ["Pacific/Kiritimati", "Pacific/Pago_Pago", "UTC"])
    func monthFollowsTheCalendarTimeZone(timeZone: String) throws {
        let calendar = Calendar.fixed(timeZone)
        let lastMinuteOfMarch = calendar.date(
            from: DateComponents(year: 2025, month: 3, day: 31, hour: 23, minute: 59)
        )!
        let grouped = EventGrouping.groupedByMonth([BrushingEvent(timestamp: lastMinuteOfMarch)], calendar: calendar)
        try #require(grouped.count == 1)
        #expect(grouped[0].0 == "March 2025")
    }
}
