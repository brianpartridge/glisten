//
//  PhotoService.swift
//  Glisten
//

import Foundation

@MainActor
public protocol PhotoService {
    func requestAuthorization() async -> Bool
    func getAlbumTitle(for identifier: String) -> String?
    /// A random photo from the album. It never returns one of `excludedIdentifiers`.
    func getRandomPhotoIdentifier(
        from albumIdentifier: String,
        viewedIdentifiers: [String],
        recentlyUsedIdentifiers: [String],
        excludedIdentifiers: [String]
    ) -> String?
    func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data?
    func loadThumbnailData(for localIdentifier: String) async -> Data?
    /// The identifiers of all image photos in the album. The debug filter demo samples them.
    func photoIdentifiers(inAlbum albumIdentifier: String) -> [String]
    /// Adds the image to the photo library. Returns the identifier of the new photo, or nil
    /// when the save fails.
    func saveImageToLibrary(_ imageData: Data) async -> String?
}

public struct FakePhotoService: PhotoService {
    public var authorizationGranted: Bool = true
    /// The photo that every album returns. `nil` acts as an empty album.
    public var photoIdentifier: String?
    /// The image data that every photo returns. `nil` acts as a failed load.
    public var imageData: Data?
    /// The data that every thumbnail returns.
    public var thumbnailData: Data?
    /// The identifier that `saveImageToLibrary` returns. Nil acts as a failed save.
    public var savedPhotoIdentifier: String?
    /// The images that `saveImageToLibrary` got. Copies of the fake share the record.
    public let savedImages = SavedImages()

    @MainActor
    public final class SavedImages {
        public private(set) var images: [Data] = []
        func append(_ data: Data) { images.append(data) }
    }

    public init(
        authorizationGranted: Bool = true,
        photoIdentifier: String? = nil,
        imageData: Data? = nil,
        thumbnailData: Data? = nil,
        savedPhotoIdentifier: String? = "saved-photo"
    ) {
        self.authorizationGranted = authorizationGranted
        self.photoIdentifier = photoIdentifier
        self.imageData = imageData
        self.thumbnailData = thumbnailData
        self.savedPhotoIdentifier = savedPhotoIdentifier
    }

    public func requestAuthorization() async -> Bool { authorizationGranted }
    public func getAlbumTitle(for identifier: String) -> String? { identifier }
    public func getRandomPhotoIdentifier(
        from albumIdentifier: String,
        viewedIdentifiers: [String],
        recentlyUsedIdentifiers: [String],
        excludedIdentifiers: [String]
    ) -> String? {
        guard let photoIdentifier, !excludedIdentifiers.contains(photoIdentifier) else { return nil }
        return photoIdentifier
    }
    public func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? { imageData }
    public func loadThumbnailData(for localIdentifier: String) async -> Data? { thumbnailData }
    /// The photos of every album: `albumPhotoIdentifiers`, or else `photoIdentifier`.
    public var albumPhotoIdentifiers: [String]?
    public func photoIdentifiers(inAlbum albumIdentifier: String) -> [String] {
        albumPhotoIdentifiers ?? photoIdentifier.map { [$0] } ?? []
    }
    public func saveImageToLibrary(_ imageData: Data) async -> String? {
        savedImages.append(imageData)
        return savedPhotoIdentifier
    }
}
