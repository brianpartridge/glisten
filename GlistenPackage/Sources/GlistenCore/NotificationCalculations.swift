//
//  NotificationCalculations.swift
//  Glisten
//

import Foundation

public enum NotificationCalculations {
    /// Returns true if a notification for the given period should be suppressed
    /// because the user has already brushed within a window around the scheduled time.
    ///
    /// The window is 2 hours before to 2 hours after the scheduled time.
    /// Only suppresses if the scheduled time has already passed today.
    public static func shouldSuppress(
        scheduledHour: Int,
        scheduledMinute: Int,
        events: [BrushingEvent],
        calendar: Calendar = .current,
        referenceDate: Date = Date()
    ) -> Bool {
        let today = calendar.startOfDay(for: referenceDate)
        guard let scheduledTime = calendar.date(bySettingHour: scheduledHour, minute: scheduledMinute, second: 0, of: today) else {
            return false
        }

        // Only suppress if the scheduled time has already passed today
        guard scheduledTime <= referenceDate else { return false }

        let windowStart = scheduledTime.addingTimeInterval(-2 * 3600)
        let windowEnd = scheduledTime.addingTimeInterval(2 * 3600)

        return events.contains { event in
            event.timestamp >= windowStart && event.timestamp <= windowEnd
        }
    }

    /// Generates a stable notification identifier for a profile + period.
    public static func notificationIdentifier(profileId: UUID, period: String) -> String {
        "glisten.\(profileId.uuidString).\(period)"
    }

    /// Returns a Date for a given hour/minute from a BrushingReminder, useful for DatePicker binding.
    public static func timeOfDay(hour: Int, minute: Int, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: Date())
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

    public static func randomMessage(for period: String, profileName: String) -> NotificationMessage {
        let messages = period == "morning" ? morningMessages : eveningMessages
        let template = messages.randomElement() ?? messages[0]
        return NotificationMessage(
            title: template.title,
            body: template.body.replacingOccurrences(of: "{name}", with: profileName)
        )
    }
}
