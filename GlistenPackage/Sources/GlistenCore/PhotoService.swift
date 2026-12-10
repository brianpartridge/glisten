//
//  PhotoService.swift
//  Glisten
//

import Foundation

/// Whether a stored album identifier names an album on this device.
///
/// iCloud sync carries the album identifier of a profile to each device, but a Photos album
/// identifier is local to one device. So another device can find no album for it.
public enum AlbumAvailability: Equatable, Sendable {
    case available
    /// Full photo access is on, and no album has the identifier.
    case notFound
    /// The app cannot read the album list, so it cannot tell if the album exists.
    case noAccess
}

/// The Photos library boundary. `RealPhotoService` in the app target conforms, and
/// `CachingPhotoService` wraps it. Tests and previews use `FakePhotoService`.
///
/// Each requirement runs on the main actor. A requirement never throws. A failure gives
/// `nil`, `false`, an empty result, or a mapping that is not `.found`, and the caller
/// gives the safe result.
@MainActor
public protocol PhotoService {
    /// Asks the user for read and write access to the photo library, if the user did not
    /// answer before. Returns true with full or limited access, and false otherwise.
    func requestAuthorization() async -> Bool
    /// True with full or limited photo access. It never asks for access, so background work,
    /// for example the cloud identifier backfill, can check it.
    func hasPhotoLibraryAccess() -> Bool
    /// The title of the album with this local identifier, or `nil` when no album on this
    /// device has the identifier or the app has no access.
    func getAlbumTitle(for identifier: String) -> String?
    /// Whether the album with this local identifier is on this device.
    ///
    /// Give `.available` when the album is found, with full or limited access. Give
    /// `.notFound` only with full access. Give `.noAccess` when the album is not found with
    /// limited access, because the album list is not complete, and always with no access.
    ///
    /// Never use this to clear a stored identifier. The album can be on another device.
    func albumAvailability(for identifier: String) -> AlbumAvailability
    /// The local identifier of one photo of the album, for a brush.
    ///
    /// Choose a photo that is not in `viewedIdentifiers` first. If there is none, avoid the
    /// last N entries of `recentlyUsedIdentifiers`, which is in time order, oldest first. N is
    /// half the photo count of the album, and at least 1. If that leaves none, choose any
    /// photo. Returns `nil` when the album is not on this device or has no photos.
    func getRandomPhotoIdentifier(from albumIdentifier: String, viewedIdentifiers: [String], recentlyUsedIdentifiers: [String]) -> String?
    /// The image data of the photo, scaled to fill the target size in pixels. The data can
    /// come from iCloud Photos, so the call can take time. Returns `nil` when the photo is not
    /// on this device or the load fails.
    func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data?
    /// The data of a small square image of the photo, for an event row. Returns `nil` when the
    /// photo is not on this device or the load fails.
    func loadThumbnailData(for localIdentifier: String) async -> Data?

    // MARK: Cloud identifiers (issue #96)

    /// Maps local identifiers of photos or albums on this device to cloud identifiers, in one batch.
    ///
    /// The result has one entry for each identifier in `localIdentifiers`. An empty list gives an
    /// empty result and does not call Photos. Photos says that the mapping can be very expensive,
    /// so call it one time for all the identifiers of a load or a save, not one time for each.
    func cloudIdentifiers(forLocalIdentifiers localIdentifiers: [String]) async -> [String: PhotoIdentifierMapping]

    /// Maps cloud identifiers to local identifiers on this device, in one batch.
    ///
    /// The result has one entry for each identifier in `cloudIdentifiers`. A string that is not
    /// a valid cloud identifier gives `.failed`. An empty list gives an empty result and does not
    /// call Photos. Never use a `.notFound` result to clear a stored identifier, because the item
    /// can be on another device.
    func localIdentifiers(forCloudIdentifiers cloudIdentifiers: [String]) async -> [String: PhotoIdentifierMapping]

    /// The `PHAssetCollectionSubtype` raw value of a smart album on this device, for example
    /// Favorites. `nil` for an album that is not a smart album, or that is not on this device.
    func smartAlbumSubtype(forAlbum localIdentifier: String) -> Int?

    /// The local identifier of the smart album with this subtype on this device, or `nil`.
    /// A smart album has no shared cloud identifier, so each device finds it by its subtype.
    func smartAlbumLocalIdentifier(forSubtype subtype: Int) -> String?

    /// Whether a photo with this local identifier is on this device.
    func photoExists(localIdentifier: String) -> Bool
}

public struct FakePhotoService: PhotoService {
    public var authorizationGranted: Bool = true
    /// The photo that every album returns. `nil` acts as an empty album.
    public var photoIdentifier: String?
    /// The image data that every photo returns. `nil` acts as a failed load.
    public var imageData: Data?
    /// The availability of each album. An album that is not in the list is available.
    public var albumAvailabilities: [String: AlbumAvailability]
    /// The mapping table: the cloud identifier of each local identifier on this fake device.
    /// A local identifier that is not in the table gives `.notFound`. Two local identifiers with
    /// the same cloud identifier make that cloud identifier give `.multipleFound`.
    public var cloudIdentifiersByLocalIdentifier: [String: String]
    /// Mappings that fail, for each identifier, local or cloud. An entry here wins over the table.
    public var failedMappings: [String: PhotoIdentifierMapping]
    /// The smart album subtype of each smart album on this fake device, by local identifier.
    public var smartAlbumSubtypesByLocalIdentifier: [String: Int]
    /// The photos of each album, by album local identifier. For an album in this table,
    /// `getRandomPhotoIdentifier` gives the first photo that was not viewed, then the first
    /// photo that was not recently used, then the first photo. For other albums it gives
    /// `photoIdentifier`.
    public var photosByAlbum: [String: [String]]

    public init(
        authorizationGranted: Bool = true,
        photoIdentifier: String? = nil,
        imageData: Data? = nil,
        albumAvailabilities: [String: AlbumAvailability] = [:],
        cloudIdentifiersByLocalIdentifier: [String: String] = [:],
        failedMappings: [String: PhotoIdentifierMapping] = [:],
        smartAlbumSubtypesByLocalIdentifier: [String: Int] = [:],
        photosByAlbum: [String: [String]] = [:]
    ) {
        self.authorizationGranted = authorizationGranted
        self.photoIdentifier = photoIdentifier
        self.imageData = imageData
        self.albumAvailabilities = albumAvailabilities
        self.cloudIdentifiersByLocalIdentifier = cloudIdentifiersByLocalIdentifier
        self.failedMappings = failedMappings
        self.smartAlbumSubtypesByLocalIdentifier = smartAlbumSubtypesByLocalIdentifier
        self.photosByAlbum = photosByAlbum
    }

    public func requestAuthorization() async -> Bool { authorizationGranted }
    public func hasPhotoLibraryAccess() -> Bool { authorizationGranted }
    /// The identifier is the title of an available album. Other albums have no title.
    public func getAlbumTitle(for identifier: String) -> String? {
        albumAvailability(for: identifier) == .available ? identifier : nil
    }
    public func albumAvailability(for identifier: String) -> AlbumAvailability {
        albumAvailabilities[identifier] ?? .available
    }
    public func getRandomPhotoIdentifier(
        from albumIdentifier: String,
        viewedIdentifiers: [String],
        recentlyUsedIdentifiers: [String]
    ) -> String? {
        guard let photos = photosByAlbum[albumIdentifier] else { return photoIdentifier }
        let viewed = Set(viewedIdentifiers)
        let recent = Set(recentlyUsedIdentifiers.suffix(max(1, photos.count / 2)))
        return photos.first { !viewed.contains($0) }
            ?? photos.first { !recent.contains($0) }
            ?? photos.first
    }
    public func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? { imageData }
    public func loadThumbnailData(for localIdentifier: String) async -> Data? { nil }

    public func cloudIdentifiers(forLocalIdentifiers localIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        var result: [String: PhotoIdentifierMapping] = [:]
        for localIdentifier in localIdentifiers {
            result[localIdentifier] = failedMappings[localIdentifier]
                ?? cloudIdentifiersByLocalIdentifier[localIdentifier].map { .found($0) }
                ?? .notFound
        }
        return result
    }

    public func localIdentifiers(forCloudIdentifiers cloudIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        var result: [String: PhotoIdentifierMapping] = [:]
        for cloudIdentifier in cloudIdentifiers {
            if let failure = failedMappings[cloudIdentifier] {
                result[cloudIdentifier] = failure
                continue
            }
            let matches = cloudIdentifiersByLocalIdentifier
                .filter { $0.value == cloudIdentifier }
                .map(\.key)
                .sorted()
            switch matches.count {
            case 0: result[cloudIdentifier] = .notFound
            case 1: result[cloudIdentifier] = .found(matches[0])
            default: result[cloudIdentifier] = .multipleFound(matches)
            }
        }
        return result
    }

    public func smartAlbumSubtype(forAlbum localIdentifier: String) -> Int? {
        smartAlbumSubtypesByLocalIdentifier[localIdentifier]
    }

    /// The first local identifier in sorted order, so the result does not depend on the
    /// dictionary order.
    public func smartAlbumLocalIdentifier(forSubtype subtype: Int) -> String? {
        smartAlbumSubtypesByLocalIdentifier.filter { $0.value == subtype }.keys.sorted().first
    }

    /// A photo exists when it is `photoIdentifier`, a photo of an album in `photosByAlbum`, or
    /// a local identifier in the mapping table.
    public func photoExists(localIdentifier: String) -> Bool {
        localIdentifier == photoIdentifier
            || photosByAlbum.values.contains { $0.contains(localIdentifier) }
            || cloudIdentifiersByLocalIdentifier[localIdentifier] != nil
    }
}
