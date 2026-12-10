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
    /// - Throws: The database error, for example a foreign key error when the profile or the
    ///   linked event is not in the database. The caller's transaction then rolls back, so no
    ///   entry of the list stays.
    @discardableResult
    public static func insert(_ entries: [TokenLedgerEntry.Draft], in db: Database) throws -> [TokenLedgerEntry] {
        try entries.map { entry in
            let row = try TokenLedgerEntry.insert { entry }.returning(\.self).fetchOne(db)
            guard let inserted = row else {
                preconditionFailure("An insert with RETURNING returns its row.")
            }
            return inserted
        }
    }
}
