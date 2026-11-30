//
//  RestoreComparison.swift
//  Glisten
//

import Foundation
import SQLiteData

/// Helpers for the diff restore of a backup package or a JSON export.
///
/// A restore writes only the rows that differ from the live rows, and deletes only the live
/// rows that the backup does not have. Then iCloud sync sends only the real changes, and an
/// unchanged row on another device is not touched.
enum RestoreComparison {
    /// The date rounded to its nearest millisecond. The database stores milliseconds, and a
    /// date read back is often a little below its stored millisecond.
    static func rounded(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }

    static func isEqual(_ live: Profile, _ restored: Profile) -> Bool {
        normalized(live) == normalized(restored)
    }

    static func isEqual(_ live: BrushingEvent, _ restored: BrushingEvent) -> Bool {
        normalized(live) == normalized(restored)
    }

    static func isEqual(_ live: TokenLedgerEntry, _ restored: TokenLedgerEntry) -> Bool {
        normalized(live) == normalized(restored)
    }

    static func normalized(_ profile: Profile) -> Profile {
        var profile = profile
        profile.birthday = rounded(profile.birthday)
        profile.celebratedStreakStart = profile.celebratedStreakStart.map(rounded)
        return profile
    }

    static func normalized(_ event: BrushingEvent) -> BrushingEvent {
        var event = event
        event.timestamp = rounded(event.timestamp)
        return event
    }

    static func normalized(_ entry: TokenLedgerEntry) -> TokenLedgerEntry {
        var entry = entry
        entry.timestamp = rounded(entry.timestamp)
        return entry
    }

    /// Deletes each live row whose identifier is not in `keep`: ledger entries, then events,
    /// then profiles. Call it inside the restore's write transaction.
    static func deleteRows(
        notIn keep: (profiles: Set<UUID>, events: Set<UUID>, entries: Set<UUID>),
        live: (profiles: Set<UUID>, events: Set<UUID>, entries: Set<UUID>),
        in db: Database
    ) throws {
        for id in live.entries.subtracting(keep.entries) {
            try TokenLedgerEntry.find(id).delete().execute(db)
        }
        for id in live.events.subtracting(keep.events) {
            try BrushingEvent.find(id).delete().execute(db)
        }
        for id in live.profiles.subtracting(keep.profiles) {
            try Profile.find(id).delete().execute(db)
        }
    }
}
