//
//  StreakMilestoneCalculations.swift
//  Glisten
//

import Foundation

/// Decides when to celebrate a streak milestone.
///
/// Rule: celebrate a milestone only when the current streak reaches a milestone that is larger
/// than every milestone already celebrated in the same unbroken streak.
///
/// - The record (`Record`) holds the largest celebrated milestone and the start day of the streak
///   that celebrated it. The record counts only when its start day is a day of the current
///   streak. A streak is a run of consecutive complete days up to today, so the current streak
///   then contains the whole streak that celebrated the milestone. A record from a broken streak
///   does not count, so a rebuilt streak celebrates 3, 7, 14, and 30 again, also when a parent
///   adds the days in the history screen.
/// - A Streak Keeper joins the current run to the streak before the repaired day. The record
///   keeps its start day, which is still inside the joined streak. The broken streak before the
///   repaired day already celebrated each milestone up to its length, so the caller passes that
///   length as `restoredStreakLength` for the check right after the purchase. A restore never
///   shows an old milestone again, but a restore that reaches a new, larger milestone shows it.
public enum StreakMilestoneCalculations {
    public static let milestones = [3, 7, 14, 30]

    public struct Milestone: Equatable, Sendable {
        public let days: Int
        public let message: String
    }

    /// The largest celebrated milestone and the start day of the streak that celebrated it.
    public struct Record: Equatable, Sendable {
        public var milestone: Int
        public var streakStart: Date?

        public init(milestone: Int, streakStart: Date?) {
            self.milestone = milestone
            self.streakStart = streakStart
        }

        public static let none = Record(milestone: 0, streakStart: nil)
    }

    public struct Evaluation: Equatable, Sendable {
        /// The milestone to celebrate now, or nil.
        public let milestone: Milestone?
        /// The record to store after this check.
        public let record: Record
    }

    /// Applies the rule for one check.
    ///
    /// - Parameters:
    ///   - currentStreak: The current streak in days.
    ///   - currentStreakStart: The first day of the current streak. Nil when the streak is 0.
    ///   - record: The stored record.
    ///   - restoredStreakLength: For the check right after a Streak Keeper purchase, the length of
    ///     the broken streak before the repaired day. Otherwise 0.
    public static func evaluate(
        currentStreak: Int,
        currentStreakStart: Date?,
        record: Record,
        restoredStreakLength: Int = 0,
        calendar: Calendar
    ) -> Evaluation {
        let celebrated = celebratedMilestone(record: record, currentStreakStart: currentStreakStart, calendar: calendar)
        let milestone = milestoneToShow(
            currentStreak: currentStreak,
            lastCelebratedMilestone: celebrated,
            restoredStreakLength: restoredStreakLength
        )
        let newMilestone = milestone?.days
            ?? max(celebrated, largestMilestone(reachedBy: restoredStreakLength) ?? 0)
        guard let currentStreakStart, newMilestone > 0 else {
            // Keep a record from a broken streak. A later Streak Keeper or history edit can join
            // that streak to the current one again.
            return Evaluation(milestone: milestone, record: record)
        }
        let newRecord = Record(milestone: newMilestone, streakStart: calendar.startOfDay(for: currentStreakStart))
        return Evaluation(milestone: milestone, record: newRecord)
    }

    /// The record's milestone when its start day is a day of the current streak, otherwise 0.
    public static func celebratedMilestone(record: Record, currentStreakStart: Date?, calendar: Calendar) -> Int {
        guard let currentStreakStart, let recordStart = record.streakStart else { return 0 }
        guard calendar.startOfDay(for: recordStart) >= calendar.startOfDay(for: currentStreakStart) else { return 0 }
        return record.milestone
    }

    /// The milestone to celebrate, given the milestone already celebrated in the current streak.
    public static func milestoneToShow(
        currentStreak: Int,
        lastCelebratedMilestone: Int,
        restoredStreakLength: Int = 0
    ) -> Milestone? {
        guard let milestone = largestMilestone(reachedBy: currentStreak) else {
            return nil
        }
        let restored = largestMilestone(reachedBy: restoredStreakLength) ?? 0
        guard milestone > max(lastCelebratedMilestone, restored) else {
            return nil
        }
        return Milestone(days: milestone, message: message(for: milestone))
    }

    /// The first day of the current streak, or nil when the streak is 0.
    public static func streakStart(events: [BrushingEvent], referenceDate: Date, calendar: Calendar) -> Date? {
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: referenceDate, calendar: calendar)
        guard streak > 0 else { return nil }
        let today = calendar.startOfDay(for: referenceDate)
        let runEnd: Date?
        if StreakCalculations.isDayComplete(today, events: events, calendar: calendar) {
            runEnd = today
        } else {
            runEnd = calendar.date(byAdding: .day, value: -1, to: today)
        }
        return runEnd.flatMap { calendar.date(byAdding: .day, value: -(streak - 1), to: $0) }
    }

    /// The first day of the most recent run of complete days, current or broken. Nil when no day
    /// is complete.
    public static func latestRunStart(events: [BrushingEvent], calendar: Calendar) -> Date? {
        let completeDays = Dictionary(grouping: events) { calendar.startOfDay(for: $0.timestamp) }
            .filter { $0.value.count >= StreakCalculations.dailyGoal }
            .keys
        guard let latest = completeDays.max() else { return nil }
        return streakStart(events: events, referenceDate: latest, calendar: calendar)
    }

    public static func message(for milestone: Int) -> String {
        switch milestone {
        case 3: return "3-day streak! You're building a great habit!"
        case 7: return "A whole week! Incredible brushing!"
        case 14: return "Two weeks strong! Your teeth are so happy!"
        case 30: return "30-day streak! You're a brushing champion!"
        default: return "\(milestone)-day streak!"
        }
    }

    private static func largestMilestone(reachedBy streak: Int) -> Int? {
        milestones.last { streak >= $0 }
    }
}
