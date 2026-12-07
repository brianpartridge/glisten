//
//  StreakKeeperWrites.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

/// The Streak Keeper purchase.
public enum StreakKeeperWrites {
    /// The result of a redeem, computed in its transaction.
    public struct Redemption: Equatable, Sendable {
        /// The gap that the purchase repaired.
        public let opportunity: StreakKeeperCalculations.Opportunity
        /// True when the gap day is complete after the purchase. Then the broken streak before
        /// the gap already celebrated each milestone up to its length.
        public let isGapDayComplete: Bool

        public init(opportunity: StreakKeeperCalculations.Opportunity, isGapDayComplete: Bool) {
            self.opportunity = opportunity
            self.isGapDayComplete = isGapDayComplete
        }
    }

    /// Spends tokens on a Streak Keeper and inserts the synthetic events that complete the gap
    /// day. Run it in one write transaction.
    ///
    /// The eligibility and the balance are checked again inside the transaction. The debit entry
    /// is linked to the first synthetic event. `uuid` and `log` are arguments, because this runs
    /// on the database queue. Returns the opportunity that was repaired and whether the gap day is now
    /// complete, so the caller needs no read after the write.
    @discardableResult
    public static func redeem(
        for profileID: Profile.ID,
        now: Date,
        calendar: Calendar,
        uuid: UUIDGenerator,
        log: GlistenLog,
        in db: Database
    ) throws -> Redemption {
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
            calendar: calendar,
            makeID: { uuid() }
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
                    id: uuid(),
                    profileID: profileID,
                    amount: -cost,
                    reason: .streakKeeperRedemption,
                    timestamp: now,
                    brushingEventID: synthetic.first?.id
                )
            ],
            in: db
        )
        return Redemption(
            opportunity: opportunity,
            isGapDayComplete: StreakCalculations.isDayComplete(
                opportunity.gapDay,
                events: allEvents + synthetic,
                calendar: calendar
            )
        )
    }
}
