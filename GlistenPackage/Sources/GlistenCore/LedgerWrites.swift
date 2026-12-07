//
//  LedgerWrites.swift
//  Glisten
//

import Foundation
import SQLiteData

/// The writes of the token ledger. Each function runs inside the caller's write transaction
/// and names its columns.
public enum LedgerWrites {
    /// Inserts new ledger entries and returns the stored rows, in the same order. A draft with
    /// no id gets its id from the `uuid()` default of the id column.
    @discardableResult
    public static func insert(_ entries: [TokenLedgerEntry.Draft], in db: Database) throws -> [TokenLedgerEntry] {
        try entries.map { entry in
            guard let inserted = try TokenLedgerEntry.insert { entry }.returning(\.self).fetchOne(db) else {
                preconditionFailure("An insert with RETURNING returns its row.")
            }
            return inserted
        }
    }
}
