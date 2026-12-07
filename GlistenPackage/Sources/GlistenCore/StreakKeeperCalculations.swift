//
//  StreakKeeperCalculations.swift
//  Glisten
//

import Foundation

public enum StreakKeeperCalculations {
    /// Hours used for synthetic brushing events inserted by a Streak Keeper.
    public static let morningHour = 8
    public static let eveningHour = 20

    /// A gap older than this many days is no longer surfaced as a prompt on the profile screen.
    public static let promptWindowDays = 7

    /// A single missed day that, if completed, would reconnect a past streak to the present.
    public struct Opportunity: Equatable, Sendable {
        /// Start of the missed calendar day.
        public let gapDay: Date
        /// Brushing events already recorded on the gap day (0 or 1).
        public let existingBrushCount: Int
        /// Synthetic events needed to complete the gap day.
        public let syntheticEventsNeeded: Int
        /// Length of the streak that ended the day before the gap.
        public let brokenStreakLength: Int
        /// Length of the current run (today, or yesterday under the grace rule) that follows the gap.
        public let currentRunLength: Int

        /// Streak length after the gap day is completed.
        public var resultingStreakLength: Int {
            brokenStreakLength + 1 + currentRunLength
        }

        public init(
            gapDay: Date,
            existingBrushCount: Int,
            syntheticEventsNeeded: Int,
            brokenStreakLength: Int,
            currentRunLength: Int
        ) {
            self.gapDay = gapDay
            self.existingBrushCount = existingBrushCount
            self.syntheticEventsNeeded = syntheticEventsNeeded
            self.brokenStreakLength = brokenStreakLength
            self.currentRunLength = currentRunLength
        }
    }

    /// Finds the most recent broken streak that a single Streak Keeper can repair.
    ///
    /// Walks back from the start of the current run (today if complete, otherwise yesterday —
    /// mirroring `StreakCalculations.currentStreak`'s grace rule) to the first incomplete day.
    /// When there is no current run, yesterday is the gap (today is still in its grace period).
    /// Returns an opportunity only when the day before the gap is complete, i.e. exactly one
    /// missed day separates a past streak from the present.
    public static func opportunity(
        events: [BrushingEvent],
        referenceDate: Date,
        calendar: Calendar
    ) -> Opportunity? {
        let today = calendar.startOfDay(for: referenceDate)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return nil }

        let currentRun = StreakCalculations.currentStreak(
            from: events,
            referenceDate: referenceDate,
            calendar: calendar
        )

        let gapDay: Date
        if currentRun == 0 {
            gapDay = yesterday
        } else {
            let runStart = StreakCalculations.isDayComplete(today, events: events, calendar: calendar) ? today : yesterday
            guard let candidate = calendar.date(byAdding: .day, value: -currentRun, to: runStart) else { return nil }
            gapDay = candidate
        }

        let existingCount = StreakCalculations.brushCountForDay(gapDay, events: events, calendar: calendar)
        guard existingCount < StreakCalculations.dailyGoal else { return nil }

        guard let dayBeforeGap = calendar.date(byAdding: .day, value: -1, to: gapDay),
              StreakCalculations.isDayComplete(dayBeforeGap, events: events, calendar: calendar)
        else { return nil }

        let brokenStreak = StreakCalculations.currentStreak(
            from: events,
            referenceDate: dayBeforeGap,
            calendar: calendar
        )
        guard brokenStreak > 0 else { return nil }

        return Opportunity(
            gapDay: gapDay,
            existingBrushCount: existingCount,
            syntheticEventsNeeded: StreakCalculations.dailyGoal - existingCount,
            brokenStreakLength: brokenStreak,
            currentRunLength: currentRun
        )
    }

    /// Whether the gap is recent enough to prompt about on the profile screen.
    public static func isRecent(
        _ opportunity: Opportunity,
        referenceDate: Date,
        calendar: Calendar
    ) -> Bool {
        let today = calendar.startOfDay(for: referenceDate)
        let gap = calendar.startOfDay(for: opportunity.gapDay)
        guard let days = calendar.dateComponents([.day], from: gap, to: today).day else { return false }
        return days >= 0 && days <= promptWindowDays
    }

    /// Builds the synthetic events needed to complete the gap day.
    ///
    /// Uses the morning and evening slots. When one event already exists, the slot farthest
    /// from it is chosen so the day reads naturally in history. `makeID` gives the id of each
    /// event.
    public static func syntheticEvents(
        profileID: UUID,
        for opportunity: Opportunity,
        existingEvents: [BrushingEvent],
        calendar: Calendar,
        makeID: () -> UUID
    ) -> [BrushingEvent] {
        guard let morning = calendar.date(bySettingHour: morningHour, minute: 0, second: 0, of: opportunity.gapDay),
              let evening = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: opportunity.gapDay)
        else { return [] }

        var slots = [morning, evening]
        let existingOnGapDay = existingEvents.filter { calendar.isDate($0.timestamp, inSameDayAs: opportunity.gapDay) }
        if let existing = existingOnGapDay.first {
            // Drop the slot closest to the existing event.
            let closest = slots.min { abs($0.timeIntervalSince(existing.timestamp)) < abs($1.timeIntervalSince(existing.timestamp)) }
            slots.removeAll { $0 == closest }
        }

        return slots
            .prefix(opportunity.syntheticEventsNeeded)
            .map { BrushingEvent(id: makeID(), profileID: profileID, timestamp: $0, isStreakKeeper: true) }
    }
}
