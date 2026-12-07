//
//  BrushSave.swift
//  Glisten
//

import Dependencies
import Foundation
import GRDB
import SQLiteData

/// The rows that a brush save wrote, and the events of the profile after the write.
/// `BrushingActivityViewModel` makes it with `write(_:now:calendar:uuid:in:)`.
public struct BrushSave: Equatable, Sendable {
    public var event: BrushingEvent
    public var ledgerEntries: [TokenLedgerEntry]
    /// All events of the profile, the new event included, newest first.
    public var allEvents: [BrushingEvent]

    /// Inserts the event, reads all events of the profile, asks `TokenCalculations` for the
    /// ledger entries, and inserts them. Call it inside one write transaction, so an event with
    /// no tokens, or tokens with no event, cannot occur. The inserts name their columns.
    /// `uuid` gives the ledger entry ids. It is an argument, because this runs on the database
    /// queue.
    static func write(
        _ event: BrushingEvent,
        now: Date,
        calendar: Calendar,
        uuid: UUIDGenerator,
        in db: Database
    ) throws -> BrushSave {
        try EventWrites.insert(event, in: db)

        let allEvents = try BrushingEvent.forProfile(event.profileID).fetchAll(db)
        let entries = TokenCalculations.entries(
            profileID: event.profileID,
            brushingEventID: event.id,
            allEventsAfterSave: allEvents,
            now: now,
            calendar: calendar,
            makeID: { uuid() }
        )
        try LedgerWrites.insert(entries, in: db)
        return BrushSave(event: event, ledgerEntries: entries, allEvents: allEvents)
    }
}
