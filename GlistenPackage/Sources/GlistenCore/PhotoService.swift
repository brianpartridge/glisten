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
}

public struct FakePhotoService: PhotoService {
    public var authorizationGranted: Bool = true
    /// The photo that every album returns. `nil` acts as an empty album.
    public var photoIdentifier: String?
    /// The image data that every photo returns. `nil` acts as a failed load.
    public var imageData: Data?
    /// The availability of each album. An album that is not in the list is available.
    public var albumAvailabilities: [String: AlbumAvailability]

    public init(
        authorizationGranted: Bool = true,
        photoIdentifier: String? = nil,
        imageData: Data? = nil,
        albumAvailabilities: [String: AlbumAvailability] = [:]
    ) {
        self.authorizationGranted = authorizationGranted
        self.photoIdentifier = photoIdentifier
        self.imageData = imageData
        self.albumAvailabilities = albumAvailabilities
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
}
