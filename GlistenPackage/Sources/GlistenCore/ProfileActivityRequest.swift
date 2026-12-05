//
//  ProfileActivityRequest.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

/// One profile, its events, and its token balance, read in one transaction. A `@Fetch` of this
/// request observes the three tables, so a brush, a delete, an edit, or a ledger change, also
/// one from iCloud sync, updates the value.
///
/// The profile screen, the history, and the Rewards Shop use it. Each screen computes its
/// state from the value in a `nonisolated static` function.
struct ProfileActivityRequest: FetchKeyRequest {
    struct Value: Equatable, Sendable {
        /// Nil when the profile is not in the database, for example after a delete.
        var profile: Profile?
        /// The events of the profile, the newest first.
        var events: [BrushingEvent] = []
        /// See `TokenLedger.balance(of:log:)`.
        var tokenBalance = 0
    }

    let profileID: UUID

    func fetch(_ db: Database) throws -> Value {
        @Dependency(\.glistenLog) var log
        return try Value(
            profile: Profile.find(profileID).fetchOne(db),
            events: BrushingEvent.forProfile(profileID).fetchAll(db),
            tokenBalance: TokenLedger.balance(
                of: TokenLedgerEntry.forProfile(profileID).fetchAll(db),
                log: log
            )
        )
    }
}
