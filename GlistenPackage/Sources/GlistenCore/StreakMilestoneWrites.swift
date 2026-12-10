//
//  StreakMilestoneWrites.swift
//  Glisten
//

import Foundation
import SQLiteData

/// The reads and writes of the streak milestone record. Each function runs inside the caller's
/// transaction and names its columns. See `StreakMilestoneCalculations` for the rule.
public enum StreakMilestoneWrites {
    /// The milestone record of the profile. Nil when the profile is not in the database.
    /// - Throws: The database error.
    public static func record(
        for profileID: Profile.ID,
        in db: Database
    ) throws -> StreakMilestoneCalculations.Record? {
        // Select only the two record columns, so the read does not copy the avatar.
        let row: (Int, Date?)? = try Profile
            .find(profileID)
            .select { ($0.lastCelebratedMilestone, $0.celebratedStreakStart) }
            .fetchOne(db)
        guard let (milestone, streakStart) = row else { return nil }
        return StreakMilestoneCalculations.Record(milestone: milestone, streakStart: streakStart)
    }

    /// Stores the milestone record of the profile. It writes only the two record columns. A
    /// profile that is not in the database is not created.
    /// - Throws: The database error.
    public static func setRecord(
        _ record: StreakMilestoneCalculations.Record,
        for profileID: Profile.ID,
        in db: Database
    ) throws {
        try Profile.find(profileID).update {
            $0.lastCelebratedMilestone = record.milestone
            $0.celebratedStreakStart = record.streakStart
        }
        .execute(db)
    }

    /// Checks for a streak milestone right after a brush or a purchase. Run it in one write
    /// transaction.
    ///
    /// It reads the events and the record, applies `StreakMilestoneCalculations.evaluate`, and
    /// stores a changed record in the same transaction, so no sync write can commit between the
    /// read and the write. It runs after the caller's own write commits, so it sees that write.
    ///
    /// - Parameter repairedGap: For the check right after a Streak Keeper purchase that
    ///   completed the gap day, the gap that it repaired. Otherwise nil. A sync delete after the
    ///   purchase can split the streak again, so the events of this transaction decide: the
    ///   broken streak counts as celebrated only for its days that the current streak still
    ///   holds. See `restoredStreakLength(repairedGap:currentStreakStart:calendar:)`.
    /// - Returns: The milestone to celebrate, or nil. Nil when the profile is not in the database.
    /// - Throws: The database error.
    public static func evaluate(
        profileID: Profile.ID,
        now: Date,
        calendar: Calendar,
        repairedGap: StreakKeeperCalculations.Opportunity? = nil,
        in db: Database
    ) throws -> StreakMilestoneCalculations.Milestone? {
        guard let record = try record(for: profileID, in: db) else { return nil }
        let events = try BrushingEvent.forProfile(profileID).fetchAll(db)
        let currentStreakStart = StreakMilestoneCalculations.streakStart(
            events: events,
            referenceDate: now,
            calendar: calendar
        )
        let evaluation = StreakMilestoneCalculations.evaluate(
            currentStreak: StreakCalculations.currentStreak(from: events, referenceDate: now, calendar: calendar),
            currentStreakStart: currentStreakStart,
            record: record,
            restoredStreakLength: restoredStreakLength(
                repairedGap: repairedGap,
                currentStreakStart: currentStreakStart,
                calendar: calendar
            ),
            calendar: calendar
        )
        if evaluation.record != record {
            try setRecord(evaluation.record, for: profileID, in: db)
        }
        return evaluation.milestone
    }

    /// The days of the broken streak before the repaired gap that the current streak still
    /// holds: the broken streak length, capped at the days from the current streak start to the
    /// gap day. 0 when there is no gap, no current streak, or the current streak starts after
    /// the gap day.
    static func restoredStreakLength(
        repairedGap: StreakKeeperCalculations.Opportunity?,
        currentStreakStart: Date?,
        calendar: Calendar
    ) -> Int {
        guard let repairedGap, let currentStreakStart else { return 0 }
        // Step one calendar day at a time. A day that daylight saving time shortens is still one
        // day, and an era change in the calendar does not reset the count. The loop stops at the
        // broken streak length, so it is short.
        let gapDay = calendar.startOfDay(for: repairedGap.gapDay)
        var day = calendar.startOfDay(for: currentStreakStart)
        var heldDays = 0
        while day < gapDay, heldDays < repairedGap.brokenStreakLength,
              let next = calendar.date(byAdding: .day, value: 1, to: day) {
            day = calendar.startOfDay(for: next)
            heldDays += 1
        }
        return day <= gapDay ? heldDays : 0
    }
}
