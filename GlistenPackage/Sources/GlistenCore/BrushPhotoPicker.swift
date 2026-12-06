//
//  BrushPhotoPicker.swift
//  Glisten
//

import Foundation

/// Picks the photo of a brush (issue #96).
public enum BrushPhotoPicker {
    /// A picked photo.
    public struct Photo: Equatable, Sendable {
        public let localIdentifier: String
        /// `nil` when the mapping failed.
        public let cloudIdentifier: String?
    }

    /// Picks a photo from the album of the profile on this device.
    ///
    /// The album entries and the album column can name an album of another device, so the
    /// album is resolved first (`AlbumResolver`). The no-repeat rule compares the photo of an
    /// event by its cloud identifier when it maps on this device, and by its local identifier
    /// when it does not (`EventPhotoIdentifiers`).
    /// - Parameters:
    ///   - albumColumn: The old `profiles.selectedAlbumIdentifier` value.
    ///   - events: The events of the profile, in any order.
    @MainActor
    public static func pick(
        albumColumn: String?,
        selections: [ProfileAlbumSelection],
        events: [BrushingEvent],
        photoService: any PhotoService
    ) async -> Photo? {
        let resolution = await AlbumResolver.resolve(
            selections: selections,
            legacyIdentifier: albumColumn,
            photoService: photoService
        )
        guard let albumIdentifier = resolution.localIdentifier else { return nil }

        let recentPhotoIdentifiers = await EventPhotoIdentifiers.identifiers(
            of: events.sorted(by: { $0.timestamp < $1.timestamp }),
            photoService: photoService
        )
        guard let localIdentifier = photoService.getRandomPhotoIdentifier(
            from: albumIdentifier,
            viewedIdentifiers: Set(recentPhotoIdentifiers).sorted(),
            recentlyUsedIdentifiers: recentPhotoIdentifiers
        ) else { return nil }

        let cloudIdentifier = await photoService
            .cloudIdentifiers(forLocalIdentifiers: [localIdentifier])[localIdentifier]?.identifier
        return Photo(localIdentifier: localIdentifier, cloudIdentifier: cloudIdentifier)
    }
}
