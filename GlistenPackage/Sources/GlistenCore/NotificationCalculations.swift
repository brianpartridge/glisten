//
//  NotificationCalculations.swift
//  Glisten
//

import Foundation

public enum NotificationCalculations {
    /// Generates a stable notification identifier for a profile + period.
    public static func notificationIdentifier(profileId: UUID, period: String) -> String {
        "glisten.\(profileId.uuidString).\(period)"
    }

    /// Returns a Date for a given hour/minute from a BrushingReminder, useful for DatePicker binding.
    /// The date is on the same day as `referenceDate`, in `calendar`.
    public static func timeOfDay(
        hour: Int,
        minute: Int,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Date {
        let today = calendar.startOfDay(for: referenceDate)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today) ?? today
    }

    /// Extracts hour and minute from a Date.
    public static func components(from date: Date, calendar: Calendar = .current) -> (hour: Int, minute: Int) {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return (hour: comps.hour ?? 0, minute: comps.minute ?? 0)
    }

    // MARK: - Notification Messages

    public struct NotificationMessage: Sendable {
        public let title: String
        public let body: String
    }

    public static let morningMessages: [NotificationMessage] = [
        NotificationMessage(title: "Rise and shine!", body: "{name}, time to brush those teeth!"),
        NotificationMessage(title: "Good morning!", body: "{name}, your toothbrush is waiting!"),
        NotificationMessage(title: "Start the day sparkling!", body: "{name}, time to brush!"),
        NotificationMessage(title: "Morning, superstar!", body: "{name}, let's brush!"),
        NotificationMessage(title: "Wake up those teeth!", body: "{name}, time to brush!"),
    ]

    public static let eveningMessages: [NotificationMessage] = [
        NotificationMessage(title: "Almost bedtime!", body: "{name}, don't forget to brush!"),
        NotificationMessage(title: "Brushing time!", body: "{name}, time to brush before bed! A new photo is waiting."),
        NotificationMessage(title: "Brush, brush, brush!", body: "{name}, then off to dreamland."),
        NotificationMessage(title: "Bedtime brushing time!", body: "{name}, what photo will you reveal?"),
        NotificationMessage(title: "Last thing before bed!", body: "{name}, time to brush!"),
    ]

    /// Picks a message for `period` with `generator`, and puts `profileName` in the body.
    public static func randomMessage(
        for period: String,
        profileName: String,
        using generator: inout some RandomNumberGenerator
    ) -> NotificationMessage {
        let messages = period == "morning" ? morningMessages : eveningMessages
        let template = messages.randomElement(using: &generator) ?? messages[0]
        return NotificationMessage(
            title: template.title,
            body: template.body.replacingOccurrences(of: "{name}", with: profileName)
        )
    }

    /// Picks a message using the system random number generator.
    public static func randomMessage(for period: String, profileName: String) -> NotificationMessage {
        var generator = SystemRandomNumberGenerator()
        return randomMessage(for: period, profileName: profileName, using: &generator)
    }
}
