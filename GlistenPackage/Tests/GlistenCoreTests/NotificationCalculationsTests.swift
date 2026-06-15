//
//  NotificationCalculationsTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

struct NotificationCalculationsTests {

    private let calendar = Calendar.current

    private func date(year: Int, month: Int, day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: - shouldSuppress

    @Test func suppressWhenBrushedWithinWindow() {
        // Scheduled at 7:00, brushed at 7:30, reference time is 8:00
        let referenceDate = date(year: 2026, month: 3, day: 17, hour: 8)
        let events = [BrushingEvent(timestamp: date(year: 2026, month: 3, day: 17, hour: 7, minute: 30))]
        let result = NotificationCalculations.shouldSuppress(
            scheduledHour: 7,
            scheduledMinute: 0,
            events: events,
            calendar: calendar,
            referenceDate: referenceDate
        )
        #expect(result == true)
    }

    @Test func doNotSuppressWhenNoBrushingToday() {
        let referenceDate = date(year: 2026, month: 3, day: 17, hour: 8)
        let result = NotificationCalculations.shouldSuppress(
            scheduledHour: 7,
            scheduledMinute: 0,
            events: [],
            calendar: calendar,
            referenceDate: referenceDate
        )
        #expect(result == false)
    }

    @Test func doNotSuppressWhenScheduledTimeInFuture() {
        // Reference is 6:00, scheduled at 7:00 — hasn't happened yet
        let referenceDate = date(year: 2026, month: 3, day: 17, hour: 6)
        let events = [BrushingEvent(timestamp: date(year: 2026, month: 3, day: 17, hour: 5, minute: 30))]
        let result = NotificationCalculations.shouldSuppress(
            scheduledHour: 7,
            scheduledMinute: 0,
            events: events,
            calendar: calendar,
            referenceDate: referenceDate
        )
        #expect(result == false)
    }

    @Test func doNotSuppressWhenBrushingOutsideWindow() {
        // Scheduled at 7:00, brushed at 3:00 (>2h before), reference 8:00
        let referenceDate = date(year: 2026, month: 3, day: 17, hour: 8)
        let events = [BrushingEvent(timestamp: date(year: 2026, month: 3, day: 17, hour: 3))]
        let result = NotificationCalculations.shouldSuppress(
            scheduledHour: 7,
            scheduledMinute: 0,
            events: events,
            calendar: calendar,
            referenceDate: referenceDate
        )
        #expect(result == false)
    }

    @Test func suppressWhenBrushedShortlyBeforeScheduledTime() {
        // Scheduled at 19:00, brushed at 18:00 (within 2h before), reference 20:00
        let referenceDate = date(year: 2026, month: 3, day: 17, hour: 20)
        let events = [BrushingEvent(timestamp: date(year: 2026, month: 3, day: 17, hour: 18))]
        let result = NotificationCalculations.shouldSuppress(
            scheduledHour: 19,
            scheduledMinute: 0,
            events: events,
            calendar: calendar,
            referenceDate: referenceDate
        )
        #expect(result == true)
    }

    // MARK: - notificationIdentifier

    @Test func identifierFormat() {
        let id = UUID()
        let identifier = NotificationCalculations.notificationIdentifier(profileId: id, period: "morning")
        #expect(identifier == "glisten.\(id.uuidString).morning")
    }

    // MARK: - timeOfDay / components roundtrip

    @Test func timeOfDayAndComponentsRoundtrip() {
        let date = NotificationCalculations.timeOfDay(hour: 7, minute: 30, calendar: calendar)
        let comps = NotificationCalculations.components(from: date, calendar: calendar)
        #expect(comps.hour == 7)
        #expect(comps.minute == 30)
    }

    // MARK: - randomMessage

    @Test func morningMessageContainsProfileName() {
        let message = NotificationCalculations.randomMessage(for: "morning", profileName: "Emma")
        #expect(message.body.contains("Emma"))
        #expect(!message.title.isEmpty)
    }

    @Test func eveningMessageContainsProfileName() {
        let message = NotificationCalculations.randomMessage(for: "evening", profileName: "Liam")
        #expect(message.body.contains("Liam"))
        #expect(!message.title.isEmpty)
    }
}
