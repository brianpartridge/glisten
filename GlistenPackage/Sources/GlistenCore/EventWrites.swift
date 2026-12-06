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
    /// Inserts a new event.
    public static func insert(_ event: BrushingEvent, in db: Database) throws {
        try BrushingEvent.insert {
            ($0.id, $0.profileID, $0.timestamp, $0.photoLocalIdentifier, $0.isStreakKeeper, $0.photoCloudIdentifier)
        } values: {
            (
                event.id, event.profileID, event.timestamp, event.photoLocalIdentifier, event.isStreakKeeper,
                event.photoCloudIdentifier
            )
        }
        .execute(db)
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
    public static func insertForPreview(_ events: [BrushingEvent]) {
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
