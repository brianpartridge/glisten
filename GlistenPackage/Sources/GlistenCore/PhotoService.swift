//
//  PhotoService.swift
//  Glisten
//

import Foundation

@MainActor
public protocol PhotoService {
    func requestAuthorization() async -> Bool
    func getAlbumTitle(for identifier: String) -> String?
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

    public init(authorizationGranted: Bool = true, photoIdentifier: String? = nil, imageData: Data? = nil) {
        self.authorizationGranted = authorizationGranted
        self.photoIdentifier = photoIdentifier
        self.imageData = imageData
    }

    public func requestAuthorization() async -> Bool { authorizationGranted }
    public func getAlbumTitle(for identifier: String) -> String? { identifier }
    public func getRandomPhotoIdentifier(from albumIdentifier: String, viewedIdentifiers: [String], recentlyUsedIdentifiers: [String]) -> String? { photoIdentifier }
    public func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? { imageData }
    public func loadThumbnailData(for localIdentifier: String) async -> Data? { nil }
}
