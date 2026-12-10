//
//  BrushSave.swift
//  Glisten
//

import Foundation
import GRDB
import SQLiteData

/// The rows that a brush save wrote, and the events of the profile after the write.
/// `BrushingActivityViewModel` makes it with `write(_:now:calendar:in:)`.
public struct BrushSave: Equatable, Sendable {
    public var event: BrushingEvent
    public var ledgerEntries: [TokenLedgerEntry]
    /// All events of the profile, the new event included, newest first.
    public var allEvents: [BrushingEvent]

    /// Inserts the event, reads all events of the profile, asks `TokenCalculations` for the
    /// ledger entries, and inserts them. Call it inside one write transaction, so an event with
    /// no tokens, or tokens with no event, cannot occur. The database gives the ids.
    /// - Returns: The stored event, the stored ledger entries, and all events of the profile.
    /// - Throws: The database error, for example a foreign key error when the profile was
    ///   deleted. The caller then shows that the brush was not saved.
    static func write(
        _ draft: BrushingEvent.Draft,
        now: Date,
        calendar: Calendar,
        in db: Database
    ) throws -> BrushSave {
        let event = try EventWrites.insert(draft, in: db)

        let allEvents = try BrushingEvent.forProfile(event.profileID).fetchAll(db)
        let entries = TokenCalculations.entries(
            profileID: event.profileID,
            brushingEventID: event.id,
            allEventsAfterSave: allEvents,
            now: now,
            calendar: calendar
        )
        let ledgerEntries = try LedgerWrites.insert(entries, in: db)
        return BrushSave(event: event, ledgerEntries: ledgerEntries, allEvents: allEvents)
    }
}
