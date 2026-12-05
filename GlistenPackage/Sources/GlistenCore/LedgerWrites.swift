//
//  LedgerWrites.swift
//  Glisten
//

import Foundation
import SQLiteData

/// The writes of the token ledger. Each function runs inside the caller's write transaction
/// and names its columns.
public enum LedgerWrites {
    /// Inserts new ledger entries.
    public static func insert(_ entries: [TokenLedgerEntry], in db: Database) throws {
        for entry in entries {
            try TokenLedgerEntry.insert {
                ($0.id, $0.profileID, $0.amount, $0.reason, $0.timestamp, $0.brushingEventID)
            } values: {
                (entry.id, entry.profileID, entry.amount, entry.reason, entry.timestamp, entry.brushingEventID)
            }
            .execute(db)
        }
    }
}
