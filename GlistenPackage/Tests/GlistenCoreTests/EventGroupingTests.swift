//
//  EventGroupingTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

struct EventGroupingTests {
    // These events are never stored, so they need no real profile.
    private let profileID = UUID(-1)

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
            BrushingEvent(id: UUID(-1001), profileID: profileID, timestamp: old),
            BrushingEvent(id: UUID(-1002), profileID: profileID, timestamp: now)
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
            BrushingEvent(id: UUID(-1003), profileID: profileID, timestamp: day1),
            BrushingEvent(id: UUID(-1004), profileID: profileID, timestamp: day2)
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
            BrushingEvent(id: UUID(-1005), profileID: profileID, timestamp: jan),
            BrushingEvent(id: UUID(-1006), profileID: profileID, timestamp: mar)
        ]
        let grouped = EventGrouping.groupedByMonth(events, calendar: testCalendar)
        try #require(grouped.count == 2)
        // Newest month first
        #expect(grouped[0].0 == "March 2025")
        #expect(grouped[1].0 == "January 2025")
    }

    @Test func japaneseCalendarSeparatesAndOrdersMonthsAcrossAnEraChange() throws {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let gregorian = Calendar.fixed("Asia/Tokyo")
        func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
            gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        }
        // Reiwa started on 1 May 2019. May 1989 and May 2019 are both "year 1" in the Japanese
        // calendar (Heisei 1 and Reiwa 1).
        let may1989 = BrushingEvent(id: UUID(-1007), profileID: profileID, timestamp: day(1989, 5, 10))
        let april2019 = BrushingEvent(id: UUID(-1008), profileID: profileID, timestamp: day(2019, 4, 20))
        let may2019 = BrushingEvent(id: UUID(-1009), profileID: profileID, timestamp: day(2019, 5, 10))
        let june2019 = BrushingEvent(id: UUID(-1010), profileID: profileID, timestamp: day(2019, 6, 10))

        let grouped = EventGrouping.groupedByMonth([may1989, april2019, may2019, june2019], calendar: japanese)

        try #require(grouped.count == 4)
        #expect(grouped.map(\.1).map { $0.map(\.id) } == [[june2019.id], [may2019.id], [april2019.id], [may1989.id]])
        #expect(Set(grouped.map(\.0)).count == 4)
        #expect(grouped[1].0 != grouped[3].0)
    }

    @Test func japaneseCalendarGivesUniqueLabelsForAnEraChangeInsideAMonth() throws {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let gregorian = Calendar.fixed("Asia/Tokyo")
        func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
            gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        }
        // Heisei started on 8 January 1989, inside a Gregorian month.
        let events = [day(1988, 12, 20), day(1989, 1, 5), day(1989, 1, 20), day(1989, 2, 10)]
            .enumerated()
            .map { BrushingEvent(id: testID(site: 1, hour: $0.offset), profileID: profileID, timestamp: $0.element) }

        let grouped = EventGrouping.groupedByMonth(events, calendar: japanese)

        #expect(Set(grouped.map(\.0)).count == grouped.count)
        #expect(grouped.flatMap(\.1).map(\.id) == events.reversed().map(\.id))
    }

    @Test(arguments: ["Pacific/Kiritimati", "Pacific/Pago_Pago", "UTC"])
    func monthFollowsTheCalendarTimeZone(timeZone: String) throws {
        let calendar = Calendar.fixed(timeZone)
        let lastMinuteOfMarch = calendar.date(
            from: DateComponents(year: 2025, month: 3, day: 31, hour: 23, minute: 59)
        )!
        let grouped = EventGrouping.groupedByMonth([BrushingEvent(
            id: UUID(-1012),
            profileID: profileID,
            timestamp: lastMinuteOfMarch
        )], calendar: calendar)
        try #require(grouped.count == 1)
        #expect(grouped[0].0 == "March 2025")
    }
}
