//
//  TokenCalculations.swift
//  Glisten
//

import Foundation

public enum TokenCalculations {
    /// Returns the ledger entries to record after a brushing session completes.
    ///
    /// Pass `allEventsAfterSave` — the full event list including the just-saved event.
    /// The entries are drafts: the insert gives each its id.
    public static func entries(
        profileID: UUID,
        brushingEventID: UUID,
        allEventsAfterSave: [BrushingEvent],
        now: Date,
        calendar: Calendar
    ) -> [TokenLedgerEntry.Draft] {
        var result: [TokenLedgerEntry.Draft] = []

        result.append(TokenLedgerEntry.Draft(
            profileID: profileID,
            amount: 1,
            reason: .brushSession,
            timestamp: now,
            brushingEventID: brushingEventID
        ))

        let todayCount = StreakCalculations.todayBrushCount(
            from: allEventsAfterSave,
            referenceDate: now,
            calendar: calendar
        )

        guard todayCount == StreakCalculations.dailyGoal else { return result }

        result.append(TokenLedgerEntry.Draft(
            profileID: profileID,
            amount: 1,
            reason: .dailyGoalBonus,
            timestamp: now,
            brushingEventID: brushingEventID
        ))

        let streak = StreakCalculations.currentStreak(
            from: allEventsAfterSave,
            referenceDate: now,
            calendar: calendar
        )
        if streak >= 2 {
            result.append(TokenLedgerEntry.Draft(
                profileID: profileID,
                amount: 1,
                reason: .streakBonus,
                timestamp: now,
                brushingEventID: brushingEventID
            ))
        }

        return result
    }
}
