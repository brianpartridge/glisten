//
//  StreakKeeperWrites.swift
//  Glisten
//

import Foundation
import SQLiteData

/// The Streak Keeper purchase.
public enum StreakKeeperWrites {
    /// Spends tokens on a Streak Keeper and inserts the synthetic events that complete the gap
    /// day. Run it in one write transaction.
    ///
    /// The eligibility and the balance are checked again inside the transaction. The debit entry
    /// is linked to the first synthetic event. `log` is an argument, because this runs on the
    /// database queue. Returns the opportunity that was repaired.
    @discardableResult
    public static func redeem(
        for profileID: Profile.ID,
        now: Date,
        calendar: Calendar,
        log: GlistenLog,
        in db: Database
    ) throws -> StreakKeeperCalculations.Opportunity {
        let cost = RewardItem.streakKeeper.cost
        let allEvents = try BrushingEvent.forProfile(profileID).fetchAll(db)

        guard let opportunity = StreakKeeperCalculations.opportunity(
            events: allEvents,
            referenceDate: now,
            calendar: calendar
        ) else {
            throw RewardError.streakKeeperNotEligible
        }

        let entries = try TokenLedgerEntry.forProfile(profileID).fetchAll(db)
        guard TokenLedger.balance(of: entries, log: log) >= cost else {
            throw RewardError.insufficientTokens
        }

        let synthetic = StreakKeeperCalculations.syntheticEvents(
            profileID: profileID,
            for: opportunity,
            existingEvents: allEvents,
            calendar: calendar
        )
        guard !synthetic.isEmpty else {
            throw RewardError.streakKeeperNotEligible
        }

        for event in synthetic {
            try EventWrites.insert(event, in: db)
        }
        try LedgerWrites.insert(
            [
                TokenLedgerEntry(
                    profileID: profileID,
                    amount: -cost,
                    reason: .streakKeeperRedemption,
                    timestamp: now,
                    brushingEventID: synthetic.first?.id
                )
            ],
            in: db
        )
        return opportunity
    }
}
