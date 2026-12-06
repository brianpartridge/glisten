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
}
