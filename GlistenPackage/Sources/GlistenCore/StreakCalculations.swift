//
//  StreakCalculations.swift
//  Glisten
//

import Foundation

public enum StreakCalculations {
    public static let dailyGoal = 2

    /// Returns the number of brushing events on a given calendar day.
    public static func brushCountForDay(
        _ date: Date,
        events: [BrushingEvent],
        calendar: Calendar = .current
    ) -> Int {
        events.filter { calendar.isDate($0.timestamp, inSameDayAs: date) }.count
    }

    /// Returns true if the daily goal (2 brushing events) is met for the given day.
    public static func isDayComplete(
        _ date: Date,
        events: [BrushingEvent],
        calendar: Calendar = .current
    ) -> Bool {
        brushCountForDay(date, events: events, calendar: calendar) >= dailyGoal
    }

    /// Returns the current streak: consecutive completed calendar days ending at today or yesterday.
    ///
    /// If today is complete, the streak includes today and counts backward.
    /// If today is not complete but yesterday is, the streak starts from yesterday
    /// (grace period — the user may not have had a chance to brush yet today).
    public static func currentStreak(
        from events: [BrushingEvent],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        let completedDays = uniqueCompletedDays(events: events, calendar: calendar)
        guard !completedDays.isEmpty else { return 0 }

        let today = calendar.startOfDay(for: referenceDate)

        let startDay: Date
        if completedDays.contains(today) {
            startDay = today
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
                  completedDays.contains(yesterday) {
            startDay = yesterday
        } else {
            return 0
        }

        var streak = 0
        var checkDay = startDay
        while completedDays.contains(checkDay) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: checkDay) else { break }
            checkDay = previous
        }

        return streak
    }

    /// Returns the longest streak of consecutive completed days ever achieved.
    public static func longestStreak(
        from events: [BrushingEvent],
        calendar: Calendar = .current
    ) -> Int {
        let completedDays = uniqueCompletedDays(events: events, calendar: calendar).sorted()
        guard !completedDays.isEmpty else { return 0 }

        var longest = 1
        var current = 1

        for i in 1..<completedDays.count {
            if let expectedNext = calendar.date(byAdding: .day, value: 1, to: completedDays[i - 1]),
               calendar.isDate(completedDays[i], inSameDayAs: expectedNext) {
                current += 1
                longest = max(longest, current)
            } else {
                current = 1
            }
        }

        return longest
    }

    /// Returns the number of brushing events today (0, 1, 2, ...).
    public static func todayBrushCount(
        from events: [BrushingEvent],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        brushCountForDay(referenceDate, events: events, calendar: calendar)
    }

    // MARK: - Private

    /// Returns start-of-day dates for days that meet the daily brushing goal.
    private static func uniqueCompletedDays(
        events: [BrushingEvent],
        calendar: Calendar
    ) -> Set<Date> {
        let dayGroups = Dictionary(grouping: events) { event in
            calendar.startOfDay(for: event.timestamp)
        }
        return Set(dayGroups.filter { $0.value.count >= dailyGoal }.keys)
    }
}
