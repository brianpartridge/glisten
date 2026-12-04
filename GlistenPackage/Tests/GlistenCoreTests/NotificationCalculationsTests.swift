//
//  NotificationCalculationsTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

struct NotificationCalculationsTests {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    private func date(year: Int, month: Int, day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: - notificationIdentifier

    @Test func identifierFormat() {
        let id = UUID(-1)
        let identifier = NotificationCalculations.notificationIdentifier(profileId: id, period: "morning")
        #expect(identifier == "glisten.\(id.uuidString).morning")
    }

    // MARK: - timeOfDay / components roundtrip

    @Test func timeOfDayAndComponentsRoundtrip() {
        let reference = date(year: 2026, month: 3, day: 14)
        let date = NotificationCalculations.timeOfDay(
            hour: 7, minute: 30, referenceDate: reference, calendar: calendar
        )
        let comps = NotificationCalculations.components(from: date, calendar: calendar)
        #expect(comps.hour == 7)
        #expect(comps.minute == 30)
    }

    @Test func timeOfDayUsesReferenceDateAndCalendar() {
        let reference = date(year: 2026, month: 3, day: 14, hour: 22, minute: 15)
        let result = NotificationCalculations.timeOfDay(
            hour: 7, minute: 30, referenceDate: reference, calendar: calendar
        )
        #expect(result == date(year: 2026, month: 3, day: 14, hour: 7, minute: 30))
    }

    @Test func timeOfDayDependsOnCalendarTimeZone() {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 22:15 on 14 March in New York is already 15 March in Tokyo.
        let reference = date(year: 2026, month: 3, day: 14, hour: 22, minute: 15)
        let result = NotificationCalculations.timeOfDay(
            hour: 7, minute: 30, referenceDate: reference, calendar: tokyo
        )
        #expect(result == tokyo.date(from: DateComponents(year: 2026, month: 3, day: 15, hour: 7, minute: 30)))
    }

    // MARK: - randomMessage

    @Test func seededGeneratorGivesRepeatableMessages() {
        var first = SeededRandomNumberGenerator(seed: 7)
        var second = SeededRandomNumberGenerator(seed: 7)
        for period in ["morning", "evening", "morning", "evening"] {
            let firstMessage = NotificationCalculations.randomMessage(for: period, profileName: "Ava", using: &first)
            let secondMessage = NotificationCalculations.randomMessage(for: period, profileName: "Ava", using: &second)
            #expect(firstMessage.title == secondMessage.title)
            #expect(firstMessage.body == secondMessage.body)
        }
    }

    @Test func seededMessageComesFromThePeriodList() {
        var generator = SeededRandomNumberGenerator(seed: 42)
        let message = NotificationCalculations.randomMessage(for: "evening", profileName: "Ava", using: &generator)
        let titles = NotificationCalculations.eveningMessages.map(\.title)
        #expect(titles.contains(message.title))
        #expect(message.body.contains("Ava"))
        #expect(!message.body.contains("{name}"))
    }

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
