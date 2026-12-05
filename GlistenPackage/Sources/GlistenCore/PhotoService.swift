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

@MainActor
public protocol PhotoService {
    func requestAuthorization() async -> Bool
    func getAlbumTitle(for identifier: String) -> String?
    /// Never use this to clear a stored identifier. The album can be on another device.
    func albumAvailability(for identifier: String) -> AlbumAvailability
    func getRandomPhotoIdentifier(from albumIdentifier: String, viewedIdentifiers: [String], recentlyUsedIdentifiers: [String]) -> String?
    func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data?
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

    public init(
        authorizationGranted: Bool = true,
        photoIdentifier: String? = nil,
        imageData: Data? = nil,
        albumAvailabilities: [String: AlbumAvailability] = [:],
        cloudIdentifiersByLocalIdentifier: [String: String] = [:],
        failedMappings: [String: PhotoIdentifierMapping] = [:]
    ) {
        self.authorizationGranted = authorizationGranted
        self.photoIdentifier = photoIdentifier
        self.imageData = imageData
        self.albumAvailabilities = albumAvailabilities
        self.cloudIdentifiersByLocalIdentifier = cloudIdentifiersByLocalIdentifier
        self.failedMappings = failedMappings
    }

    public func requestAuthorization() async -> Bool { authorizationGranted }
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
    ) -> String? { photoIdentifier }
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
}
