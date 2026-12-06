//
//  ProfileWrites.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

/// The writes of the profiles. Each function runs inside the caller's write transaction and
/// names its columns.
public enum ProfileWrites {
    /// Inserts a new profile, and its album entry when the user picked an album.
    public static func insert(
        _ profile: Profile,
        albumSelection: AlbumSelectionChange? = nil,
        in db: Database
    ) throws {
        try Profile.insert {
            (
                $0.id, $0.name, $0.birthday, $0.avatarImageData, $0.selectedAlbumIdentifier,
                $0.imageRevealStyle, $0.tintColor, $0.brushingReminder, $0.lastCelebratedMilestone,
                $0.celebratedStreakStart
            )
        } values: {
            (
                profile.id, profile.name, profile.birthday, profile.avatarImageData,
                profile.selectedAlbumIdentifier, profile.imageRevealStyle, profile.tintColor,
                profile.brushingReminder, profile.lastCelebratedMilestone, profile.celebratedStreakStart
            )
        }
        .execute(db)
        if let albumSelection {
            try AlbumSelectionWrites.apply(albumSelection, in: db)
        }
    }

    /// Writes the edited fields with one `UPDATE` of only those columns. Each other column keeps
    /// its stored value, also a value that changed after the edit screen opened, for example the
    /// milestone record. Returns the stored profile after the update, or nil when the profile is
    /// not in the database. A deleted profile is not created again, and it gets no album entry.
    public static func update(id: Profile.ID, with edit: ProfileEdit, in db: Database) throws -> Profile? {
        let updated = try Profile
            .find(id)
            .update {
                $0.name = edit.name
                $0.birthday = edit.birthday
                $0.avatarImageData = edit.avatarImageData
                $0.selectedAlbumIdentifier = edit.selectedAlbumIdentifier
                $0.imageRevealStyle = edit.imageRevealStyle
                $0.tintColor = edit.tintColor
                $0.brushingReminder = edit.brushingReminder
            }
            .returning(\.self)
            .fetchOne(db)
        if updated != nil, let albumSelection = edit.albumSelection {
            try AlbumSelectionWrites.apply(albumSelection, in: db)
        }
        return updated
    }

    /// Deletes a profile. The foreign keys delete its events, ledger entries, and album entries.
    public static func delete(_ id: Profile.ID, in db: Database) throws {
        try Profile.find(id).delete().execute(db)
    }
}

// MARK: - Profile Edits

/// The profile fields that the edit screen owns. `ProfileWrites.update(id:with:in:)` writes only
/// these columns.
public struct ProfileEdit: Equatable, Sendable {
    public var name: String
    public var birthday: Date
    public var avatarImageData: Data?
    public var selectedAlbumIdentifier: String?
    public var imageRevealStyle: ImageRevealStyle
    public var tintColor: ProfileColor
    public var brushingReminder: BrushingReminder
    /// A new album entry, when the user picked an album. `nil` keeps the album entries.
    public var albumSelection: AlbumSelectionChange?

    public init(
        name: String,
        birthday: Date,
        avatarImageData: Data?,
        selectedAlbumIdentifier: String?,
        imageRevealStyle: ImageRevealStyle,
        tintColor: ProfileColor,
        brushingReminder: BrushingReminder,
        albumSelection: AlbumSelectionChange? = nil
    ) {
        self.name = name
        self.birthday = birthday
        self.avatarImageData = avatarImageData
        self.selectedAlbumIdentifier = selectedAlbumIdentifier
        self.imageRevealStyle = imageRevealStyle
        self.tintColor = tintColor
        self.brushingReminder = brushingReminder
        self.albumSelection = albumSelection
    }

    public init(_ profile: Profile) {
        self.init(
            name: profile.name,
            birthday: profile.birthday,
            avatarImageData: profile.avatarImageData,
            selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
            imageRevealStyle: profile.imageRevealStyle,
            tintColor: profile.tintColor,
            brushingReminder: profile.brushingReminder
        )
    }
}

#if DEBUG
extension ProfileWrites {
    /// Inserts a profile into `@Dependency(\.defaultDatabase)`, for a preview. The app target
    /// does not import SQLiteData, so a preview cannot open the transaction. A failure is logged.
    @MainActor
    public static func insertForPreview(_ profile: Profile) {
        @Dependency(\.defaultDatabase) var database
        @Dependency(\.glistenLog) var log
        database.write(logging: log, "The preview profile insert failed.") { db in
            try insert(profile, in: db)
        }
    }
}
#endif
