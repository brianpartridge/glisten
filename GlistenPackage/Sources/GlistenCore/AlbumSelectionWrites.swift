//
//  AlbumSelectionWrites.swift
//  Glisten
//

import Foundation
import SQLiteData

/// The writes of the album entries of a profile (issue #96). Each function runs inside the
/// caller's write transaction and names its columns.
public enum AlbumSelectionWrites {
    /// Removes the replaced entries of the profile, then inserts the new entry for the profile.
    /// It removes only entries of the same profile. The `uuid()` default of the id column gives
    /// the id of the new entry.
    public static func apply(_ change: AlbumSelectionChange, to profileID: Profile.ID, in db: Database) throws {
        if !change.replacedSelectionIDs.isEmpty {
            try ProfileAlbumSelection
                .where { $0.profileID.eq(profileID) && $0.id.in(change.replacedSelectionIDs) }
                .delete()
                .execute(db)
        }
        try ProfileAlbumSelection.insert {
            ProfileAlbumSelection.Draft(
                profileID: profileID,
                localIdentifier: change.localIdentifier,
                cloudIdentifier: change.cloudIdentifier,
                smartAlbumSubtype: change.smartAlbumSubtype,
                createdAt: change.createdAt
            )
        }
        .execute(db)
    }
}
