//
//  EventWrites.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

/// The writes of the brushing events. Each function runs inside the caller's write transaction
/// and names its columns.
public enum EventWrites {
    /// Inserts a new event and returns the stored row. A draft with no id gets its id from the
    /// `uuid()` default of the id column.
    @discardableResult
    public static func insert(_ event: BrushingEvent.Draft, in db: Database) throws -> BrushingEvent {
        guard let inserted = try BrushingEvent.insert { event }.returning(\.self).fetchOne(db) else {
            preconditionFailure("An insert with RETURNING returns its row.")
        }
        return inserted
    }

    /// Sets the time of an event. The history edit owns only this column. An event that is
    /// not in the database is not created.
    public static func setTimestamp(_ timestamp: Date, of id: BrushingEvent.ID, in db: Database) throws {
        try BrushingEvent.find(id).update { $0.timestamp = timestamp }.execute(db)
    }

    /// Deletes an event. The foreign key sets the link of its ledger entries to NULL.
    public static func delete(_ id: BrushingEvent.ID, in db: Database) throws {
        try BrushingEvent.find(id).delete().execute(db)
    }
}

#if DEBUG
extension EventWrites {
    /// Inserts events into `@Dependency(\.defaultDatabase)` in one transaction, for a preview.
    /// The app target does not import SQLiteData, so a preview cannot open the transaction.
    /// A failure is logged.
    @MainActor
    public static func insertForPreview(_ events: [BrushingEvent.Draft]) {
        @Dependency(\.defaultDatabase) var database
        @Dependency(\.glistenLog) var log
        database.write(logging: log, "The preview event insert failed.") { db in
            for event in events {
                try insert(event, in: db)
            }
        }
    }
}
#endif
