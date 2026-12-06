//
//  Queries.swift
//  Glisten
//

import Foundation
import SQLiteData

// The shared queries. A reader that needs these rows uses these queries, so each reader gets the
// same filter and the same order.

extension Profile {
    /// All profiles in the order of the profile list. The query has no `ORDER BY`, so SQLite gives
    /// the row order. This is the order of the app before the shared queries.
    public static var inListOrder: SelectOf<Profile> {
        Profile.all.asSelect()
    }
}

extension BrushingEvent {
    /// The events of one profile, the newest first.
    public static func forProfile(_ profileID: Profile.ID) -> SelectOf<BrushingEvent> {
        BrushingEvent
            .where { $0.profileID.eq(profileID) }
            .order { $0.timestamp.desc() }
    }
}

extension ProfileAlbumSelection {
    /// The album entries of one profile. `AlbumResolver` sorts them, the newest first.
    public static func forProfile(_ profileID: Profile.ID) -> SelectOf<ProfileAlbumSelection> {
        ProfileAlbumSelection
            .where { $0.profileID.eq(profileID) }
            .order { $0.id }
    }
}

extension TokenLedgerEntry {
    /// The ledger entries of one profile, the newest first. `TokenLedger.balance(of:log:)` stops
    /// at the first overflow, so each reader of a balance uses this order.
    public static func forProfile(_ profileID: Profile.ID) -> SelectOf<TokenLedgerEntry> {
        TokenLedgerEntry
            .where { $0.profileID.eq(profileID) }
            .order { $0.timestamp.desc() }
    }
}

/// The token balance math.
public enum TokenLedger {
    /// The sum of the amounts, and at least 0. If a sum overflows `Int`, the ledger is bad:
    /// this logs an error and gives 0, so nothing can be spent and the app does not stop. A bad
    /// ledger can come from iCloud sync or a restore, so it is a runtime error.
    ///
    /// Give the entries in the order of `TokenLedgerEntry.forProfile(_:)`.
    public static func balance(of entries: [TokenLedgerEntry], log: GlistenLog) -> Int {
        var sum = 0
        for entry in entries {
            let (next, overflow) = sum.addingReportingOverflow(entry.amount)
            guard !overflow else {
                log.error(
                    .database,
                    "Token ledger sum overflow. Using a balance of 0.",
                    privateDetail: "profile \(entry.profileID)"
                )
                return 0
            }
            sum = next
        }
        return max(0, sum)
    }
}
