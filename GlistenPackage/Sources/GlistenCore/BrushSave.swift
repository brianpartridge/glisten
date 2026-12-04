//
//  BrushSave.swift
//  Glisten
//

import Foundation
import GRDB
import SQLiteData

/// The rows that a brush save wrote, and the events of the profile after the write.
/// `ProfileManager.saveBrush(_:now:calendar:)` makes it.
public struct BrushSave: Equatable, Sendable {
    public var event: BrushingEvent
    public var ledgerEntries: [TokenLedgerEntry]
    /// All events of the profile, the new event included, newest first.
    public var allEvents: [BrushingEvent]

    /// Inserts the event, reads all events of the profile, asks `TokenCalculations` for the
    /// ledger entries, and inserts them. Call it inside one write transaction, so an event with
    /// no tokens, or tokens with no event, cannot occur. The inserts name their columns.
    static func write(_ event: BrushingEvent, now: Date, calendar: Calendar, in db: Database) throws -> BrushSave {
        try BrushingEvent.insert {
            ($0.id, $0.profileID, $0.timestamp, $0.photoLocalIdentifier, $0.isStreakKeeper)
        } values: {
            (event.id, event.profileID, event.timestamp, event.photoLocalIdentifier, event.isStreakKeeper)
        }
        .execute(db)

        let allEvents = try BrushingEvent
            .where { $0.profileID.eq(event.profileID) }
            .order { $0.timestamp.desc() }
            .fetchAll(db)
        let entries = TokenCalculations.entries(
            profileID: event.profileID,
            brushingEventID: event.id,
            allEventsAfterSave: allEvents,
            now: now,
            calendar: calendar
        )
        for entry in entries {
            try TokenLedgerEntry.insert {
                ($0.id, $0.profileID, $0.amount, $0.reason, $0.timestamp, $0.brushingEventID)
            } values: {
                (entry.id, entry.profileID, entry.amount, entry.reason, entry.timestamp, entry.brushingEventID)
            }
            .execute(db)
        }
        return BrushSave(event: event, ledgerEntries: entries, allEvents: allEvents)
    }
}
