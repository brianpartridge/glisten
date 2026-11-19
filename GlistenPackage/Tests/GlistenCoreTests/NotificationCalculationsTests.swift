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
