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
/// - The stored value (`Profile.lastCelebratedMilestone`) is the largest milestone celebrated in
///   the current streak. A streak that celebrated milestone `m` is at least `m` days long until it
///   breaks. So a current streak shorter than the stored value means the stored value belongs to
///   an earlier, lost streak, and it counts as 0. Each rebuilt streak passes through 1 and 2 days,
///   which are below the smallest milestone, so 3, 7, 14, and 30 are celebrated again.
/// - A Streak Keeper joins the current run to the streak before the gap. Every milestone that the
///   earlier part reached counts as celebrated (`restoredStreakLength`), so a restore never shows
///   an old milestone again. A restore that reaches a new, larger milestone still shows it.
public enum StreakMilestoneCalculations {
    public static let milestones = [3, 7, 14, 30]

    public struct Milestone: Equatable, Sendable {
        public let days: Int
        public let message: String
    }

    /// The milestone to celebrate now, or nil.
    ///
    /// - Parameters:
    ///   - currentStreak: The current streak in days.
    ///   - lastCelebratedMilestone: The stored value. See the rule on the type.
    ///   - restoredStreakLength: The length of the part of the current streak that comes before
    ///     its most recent Streak Keeper day. 0 when the streak has no Streak Keeper day.
    public static func milestoneToShow(
        currentStreak: Int,
        lastCelebratedMilestone: Int,
        restoredStreakLength: Int = 0
    ) -> Milestone? {
        guard let milestone = largestMilestone(reachedBy: currentStreak) else {
            return nil
        }
        let celebrated = celebratedMilestone(
            currentStreak: currentStreak,
            lastCelebratedMilestone: lastCelebratedMilestone,
            restoredStreakLength: restoredStreakLength
        )
        guard milestone > celebrated else {
            return nil
        }
        return Milestone(days: milestone, message: message(for: milestone))
    }

    /// The largest milestone that counts as celebrated in the current streak, before a new
    /// celebration. Store `milestoneToShow(...)?.days ?? celebratedMilestone(...)`.
    public static func celebratedMilestone(
        currentStreak: Int,
        lastCelebratedMilestone: Int,
        restoredStreakLength: Int = 0
    ) -> Int {
        let stored = currentStreak < lastCelebratedMilestone ? 0 : lastCelebratedMilestone
        let restored = largestMilestone(reachedBy: restoredStreakLength) ?? 0
        return max(stored, restored)
    }

    /// The length of the current streak before its most recent Streak Keeper day.
    ///
    /// Returns 0 when no day of the current streak holds a Streak Keeper event.
    public static func restoredStreakLength(
        events: [BrushingEvent],
        referenceDate: Date,
        calendar: Calendar
    ) -> Int {
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: referenceDate, calendar: calendar)
        guard streak > 0 else { return 0 }
        let today = calendar.startOfDay(for: referenceDate)
        let runStart: Date
        if StreakCalculations.isDayComplete(today, events: events, calendar: calendar) {
            runStart = today
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: today) {
            runStart = yesterday
        } else {
            return 0
        }

        let keeperDays = Set(events.filter(\.isStreakKeeper).map { calendar.startOfDay(for: $0.timestamp) })
        for offset in 0..<streak {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: runStart) else { break }
            guard keeperDays.contains(day) else { continue }
            guard let dayBefore = calendar.date(byAdding: .day, value: -1, to: day),
                  StreakCalculations.isDayComplete(dayBefore, events: events, calendar: calendar)
            else { return 0 }
            return StreakCalculations.currentStreak(from: events, referenceDate: dayBefore, calendar: calendar)
        }
        return 0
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
