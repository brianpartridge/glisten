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

        let grouped = EventGrouping.groupedByMonth([])
        #expect(grouped.isEmpty)
    }

    @Test func sortOrderNewestFirst() {
        let now = Date()
        let old = now.addingTimeInterval(-86400)
        let events = [
            BrushingEvent(timestamp: old),
            BrushingEvent(timestamp: now),
        ]
        let sorted = EventGrouping.sortedDescending(events)
        #expect(sorted[0].timestamp > sorted[1].timestamp)
    }

    @Test func sameMonthGrouping() {
        let cal = Calendar.current
        let day1 = cal.date(from: DateComponents(year: 2025, month: 3, day: 1))!
        let day2 = cal.date(from: DateComponents(year: 2025, month: 3, day: 15))!
        let events = [
            BrushingEvent(timestamp: day1),
            BrushingEvent(timestamp: day2),
        ]
        let grouped = EventGrouping.groupedByMonth(events)
        #expect(grouped.count == 1)
        #expect(grouped[0].0 == "March 2025")
        #expect(grouped[0].1.count == 2)
    }

    @Test func crossMonthSorting() {
        let cal = Calendar.current
        let jan = cal.date(from: DateComponents(year: 2025, month: 1, day: 10))!
        let mar = cal.date(from: DateComponents(year: 2025, month: 3, day: 10))!
        let events = [
            BrushingEvent(timestamp: jan),
            BrushingEvent(timestamp: mar),
        ]
        let grouped = EventGrouping.groupedByMonth(events)
        #expect(grouped.count == 2)
        // Newest month first
        #expect(grouped[0].0 == "March 2025")
        #expect(grouped[1].0 == "January 2025")
    }
}
