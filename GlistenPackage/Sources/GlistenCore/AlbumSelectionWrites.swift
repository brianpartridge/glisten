//
//  AlbumSelectionWrites.swift
//  Glisten
//

import Foundation
import SQLiteData

/// The writes of the album entries of a profile (issue #96). Each function runs inside the
/// caller's write transaction and names its columns.
public enum AlbumSelectionWrites {
    /// Removes the replaced entries of the profile, then inserts the new entry. It removes only
    /// entries of the same profile.
    public static func apply(_ change: AlbumSelectionChange, in db: Database) throws {
        let selection = change.selection
        if !change.replacedSelectionIDs.isEmpty {
            try ProfileAlbumSelection
                .where { $0.profileID.eq(selection.profileID) && $0.id.in(change.replacedSelectionIDs) }
                .delete()
                .execute(db)
        }
        try ProfileAlbumSelection.insert {
            ($0.id, $0.profileID, $0.localIdentifier, $0.cloudIdentifier, $0.smartAlbumSubtype, $0.createdAt)
        } values: {
            (
                selection.id, selection.profileID, selection.localIdentifier, selection.cloudIdentifier,
                selection.smartAlbumSubtype, selection.createdAt
            )
        }
        .execute(db)
    }

    /// Sets the cloud identifier of an entry (issue #96, phase 4). The backfill owns only this
    /// column. It changes the row only while the row still has `localIdentifier`, is not a smart
    /// album, and has another cloud identifier. So a second run writes nothing, and an entry
    /// that is not in the database is not created.
    /// - Returns: True when the row changed.
    @discardableResult
    public static func setCloudIdentifier(
        _ cloudIdentifier: String,
        of id: ProfileAlbumSelection.ID,
        localIdentifier: String,
        in db: Database
    ) throws -> Bool {
        let changed = try ProfileAlbumSelection
            .find(id)
            .where {
                $0.localIdentifier.eq(localIdentifier)
                    && $0.smartAlbumSubtype.is(nil)
                    && $0.cloudIdentifier.isNot(Optional(cloudIdentifier))
            }
            .update { $0.cloudIdentifier = Optional(cloudIdentifier) }
            .returning(\.id)
            .fetchAll(db)
        return !changed.isEmpty
    }
}
