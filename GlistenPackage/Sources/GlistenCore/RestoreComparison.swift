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

    static func normalized(_ selection: ProfileAlbumSelection) -> ProfileAlbumSelection {
        var selection = selection
        selection.createdAt = selection.createdAt.map(rounded)
        return selection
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

    // MARK: Album selections

    /// Two staged album selections have one id. SQLite keeps TEXT ids that differ only in letter
    /// case as two rows, but they decode to one UUID, and the upserts would merge them.
    struct DuplicateAlbumSelectionID: Error {}

    /// The album selections of a staged copy or the live database, in id order. Throws when an
    /// id is there more than one time.
    static func albumSelections(in db: Database) throws -> [ProfileAlbumSelection] {
        let selections = try ProfileAlbumSelection.order(by: \.id).fetchAll(db)
        guard Set(selections.map(\.id)).count == selections.count else {
            throw DuplicateAlbumSelectionID()
        }
        return selections
    }

    /// Makes the album selections hold exactly `staged`, and writes only the rows that differ.
    ///
    /// Call it inside the restore's write transaction, after the profiles are written and before
    /// `deleteRows`. The rows come from a copy that was migrated to the current schema, so a
    /// full-row upsert carries every column, as in `BackupPackage.replaceAll`. A selection of a
    /// profile that the restore deletes goes with that profile through the foreign key.
    /// With `forceAllRows`, it also writes each staged row that is equal to its live row.
    static func restoreAlbumSelections(
        _ staged: [ProfileAlbumSelection],
        forceAllRows: Bool = false,
        in db: Database
    ) throws {
        // Read through the duplicate check: a repeated live id would trap in
        // `Dictionary(uniqueKeysWithValues:)`. A throw rolls the restore back.
        let live = Dictionary(uniqueKeysWithValues: try albumSelections(in: db).map { ($0.id, $0) })
        // Compare before `storedDate`: the comparison rounds each date to its millisecond.
        for var selection in staged {
            if !forceAllRows, let current = live[selection.id], normalized(current) == normalized(selection) {
                continue
            }
            selection.createdAt = selection.createdAt.map(ExportV2.storedDate)
            try ProfileAlbumSelection.upsert { selection }.execute(db)
        }
        for id in Set(live.keys).subtracting(staged.map(\.id)) {
            try ProfileAlbumSelection.find(id).delete().execute(db)
        }
    }
}
