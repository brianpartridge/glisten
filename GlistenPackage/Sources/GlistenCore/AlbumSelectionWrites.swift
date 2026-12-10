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
    /// - Throws: The database error, for example a foreign key error when the profile is not in
    ///   the database.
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

    /// Sets the cloud identifier of an entry (issue #96, phase 4). The backfill owns only this
    /// column. It changes the row only while the row still has `localIdentifier`, is not a smart
    /// album, and has another cloud identifier. So a second run writes nothing, and an entry
    /// that is not in the database is not created.
    /// - Returns: True when the row changed.
    /// - Throws: The database error.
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

    /// Adds the entry for the album column of a profile from before #96 (issue #96, phase 4).
    /// It adds it only while the profile has no entry and still has this album column, so a
    /// second run adds nothing, and a deleted profile gets no entry.
    /// - Returns: True when the entry was added.
    /// - Throws: The database error.
    @discardableResult
    public static func insertForAlbumColumn(_ selection: ProfileAlbumSelection.Draft, in db: Database) throws -> Bool {
        let profileHasColumn = try Profile
            .find(selection.profileID)
            .where { $0.selectedAlbumIdentifier.eq(Optional(selection.localIdentifier)) }
            .fetchCount(db) > 0
        let profileHasEntry = try ProfileAlbumSelection
            .where { $0.profileID.eq(selection.profileID) }
            .fetchCount(db) > 0
        guard profileHasColumn, !profileHasEntry else { return false }
        try ProfileAlbumSelection.insert { selection }.execute(db)
        return true
    }
}
