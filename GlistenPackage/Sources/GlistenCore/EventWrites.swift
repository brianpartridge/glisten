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
    /// - Throws: The database error, for example a foreign key error when the profile is not in
    ///   the database.
    @discardableResult
    public static func insert(_ event: BrushingEvent.Draft, in db: Database) throws -> BrushingEvent {
        let row = try BrushingEvent.insert { event }.returning(\.self).fetchOne(db)
        guard let inserted = row else {
            preconditionFailure("An insert with RETURNING returns its row.")
        }
        return inserted
    }

    /// Sets the time of an event. The history edit owns only this column. An event that is
    /// not in the database is not created.
    /// - Throws: The database error.
    public static func setTimestamp(_ timestamp: Date, of id: BrushingEvent.ID, in db: Database) throws {
        try BrushingEvent.find(id).update { $0.timestamp = timestamp }.execute(db)
    }

    /// Sets the cloud identifier of the photo of an event (issue #96, phase 4). The backfill
    /// owns only this column. It changes the row only while the row still has
    /// `localIdentifier` and has another cloud identifier. So a second run writes nothing, and
    /// an event that is not in the database is not created.
    /// - Returns: True when the row changed.
    /// - Throws: The database error.
    @discardableResult
    public static func setPhotoCloudIdentifier(
        _ cloudIdentifier: String,
        of id: BrushingEvent.ID,
        localIdentifier: String,
        in db: Database
    ) throws -> Bool {
        let changed = try BrushingEvent
            .find(id)
            .where { $0.photoLocalIdentifier.eq(localIdentifier) && $0.photoCloudIdentifier.isNot(Optional(cloudIdentifier)) }
            .update { $0.photoCloudIdentifier = Optional(cloudIdentifier) }
            .returning(\.id)
            .fetchAll(db)
        return !changed.isEmpty
    }

    /// Deletes an event. The foreign key sets the link of its ledger entries to NULL. The ledger
    /// entries stay, so the tokens of the event stay. An event that is not in the database gives
    /// no error.
    /// - Throws: The database error.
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
