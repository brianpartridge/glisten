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

    public init(authorizationGranted: Bool = true) {
        self.authorizationGranted = authorizationGranted
    }

    public func requestAuthorization() async -> Bool { authorizationGranted }
    public func getAlbumTitle(for identifier: String) -> String? { identifier }
    public func getRandomPhotoIdentifier(from albumIdentifier: String, viewedIdentifiers: [String], recentlyUsedIdentifiers: [String]) -> String? { nil }
    public func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? { nil }
    public func loadThumbnailData(for localIdentifier: String) async -> Data? { nil }
}
