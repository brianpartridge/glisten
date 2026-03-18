//
//  NotificationCalculations.swift
//  Glisten
//

import Foundation

enum NotificationCalculations {
    /// Returns true if a notification for the given period should be suppressed
    /// because the user has already brushed within a window around the scheduled time.
    ///
    /// The window is 2 hours before to 2 hours after the scheduled time.
    /// Only suppresses if the scheduled time has already passed today.
    static func shouldSuppress(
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
    static func notificationIdentifier(profileId: UUID, period: String) -> String {
        "glisten.\(profileId.uuidString).\(period)"
    }

    /// Returns a Date for a given hour/minute from a BrushingReminder, useful for DatePicker binding.
    static func timeOfDay(hour: Int, minute: Int, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: Date())
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today) ?? today
    }

    /// Extracts hour and minute from a Date.
    static func components(from date: Date, calendar: Calendar = .current) -> (hour: Int, minute: Int) {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return (hour: comps.hour ?? 0, minute: comps.minute ?? 0)
    }
}
