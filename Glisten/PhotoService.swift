//
//  PhotoService.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Photos
import UIKit
import GlistenCore

@Observable
final class RealPhotoService: PhotoService {
    var authorizationStatus: PHAuthorizationStatus = .notDetermined

    init() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    // MARK: - Authorization

    func requestAuthorization() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        return status == .authorized || status == .limited
    }

    func hasPhotoLibraryAccess() -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    // MARK: - Albums

    func fetchUserAlbums() -> [PHAssetCollection] {
        var albums: [PHAssetCollection] = []

        let userAlbums = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: nil
        )

        userAlbums.enumerateObjects { collection, _, _ in
            let fetchOptions = PHFetchOptions()
            fetchOptions.predicate = NSPredicate(format: "mediaType = %d", PHAssetMediaType.image.rawValue)
            let assets = PHAsset.fetchAssets(in: collection, options: fetchOptions)

            if assets.count > 0 {
                albums.append(collection)
            }
        }

        let smartAlbums = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: .any,
            options: nil
        )

        smartAlbums.enumerateObjects { collection, _, _ in
            let fetchOptions = PHFetchOptions()
            fetchOptions.predicate = NSPredicate(format: "mediaType = %d", PHAssetMediaType.image.rawValue)
            let assets = PHAsset.fetchAssets(in: collection, options: fetchOptions)

            if assets.count > 0 {
                albums.append(collection)
            }
        }

        return albums
    }

    func getAlbumTitle(for identifier: String) -> String? {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [identifier],
            options: nil
        ).firstObject else {
            return nil
        }
        return collection.localizedTitle
    }

    /// `.notFound` only with full access. With limited access or no access, the album list
    /// can be incomplete, so the answer is `.noAccess`.
    func albumAvailability(for identifier: String) -> AlbumAvailability {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        authorizationStatus = status
        guard status == .authorized || status == .limited else { return .noAccess }
        let found = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [identifier],
            options: nil
        ).firstObject != nil
        if found {
            return .available
        }
        return status == .authorized ? .notFound : .noAccess
    }

    // MARK: - Random Photo

    func getRandomPhotoIdentifier(from albumIdentifier: String, viewedIdentifiers: [String], recentlyUsedIdentifiers: [String]) -> String? {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [albumIdentifier],
            options: nil
        ).firstObject else {
            return nil
        }

        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "mediaType = %d", PHAssetMediaType.image.rawValue)

        let assets = PHAsset.fetchAssets(in: collection, options: fetchOptions)

        guard assets.count > 0 else { return nil }

        var assetsByIdentifier: [String: PHAsset] = [:]
        assets.enumerateObjects { asset, _, _ in
            assetsByIdentifier[asset.localIdentifier] = asset
        }

        let allIdentifiers = Set(assetsByIdentifier.keys)
        let seenIdentifiers = Set(viewedIdentifiers)

        let neverUsedIdentifiers = allIdentifiers.subtracting(seenIdentifiers)
        if let randomNeverUsed = neverUsedIdentifiers.randomElement() {
            return randomNeverUsed
        }

        let windowSize = max(1, assets.count / 2)
        let excludedIdentifiers = Set(recentlyUsedIdentifiers.suffix(windowSize))
        let availableIdentifiers = allIdentifiers.subtracting(excludedIdentifiers)

        if let randomIdentifier = availableIdentifiers.randomElement() {
            return randomIdentifier
        }

        return assetsByIdentifier.randomElement()?.key
    }

    // MARK: - Image Loading

    func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? {
        let image = await loadUIImage(
            for: localIdentifier,
            targetSize: CGSize(width: targetWidth, height: targetHeight),
            contentMode: .aspectFill
        )
        return image?.jpegData(compressionQuality: 0.8)
    }

    func loadThumbnailData(for localIdentifier: String) async -> Data? {
        let image = await loadUIImage(for: localIdentifier, targetSize: CGSize(width: 200, height: 200), contentMode: .aspectFill)
        return image?.jpegData(compressionQuality: 0.8)
    }

    // MARK: - Cloud Identifiers (issue #96)

    // Photos says that the mapping calls "can be very expensive", so they run off the main actor.

    func cloudIdentifiers(forLocalIdentifiers localIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        guard !localIdentifiers.isEmpty else { return [:] }
        return await Task.detached { Self.mapToCloud(localIdentifiers) }.value
    }

    /// Uses `localIdentifierMappings(for:)`, not `forSynced:`. The plain call also falls back to
    /// media content matching, so a photo can match when iCloud Photos is off.
    func localIdentifiers(forCloudIdentifiers cloudIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        guard !cloudIdentifiers.isEmpty else { return [:] }
        return await Task.detached { Self.mapToLocal(cloudIdentifiers) }.value
    }

    nonisolated private static func mapToCloud(_ localIdentifiers: [String]) -> [String: PhotoIdentifierMapping] {
        let mappings = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: localIdentifiers)
        var result: [String: PhotoIdentifierMapping] = [:]
        for (localIdentifier, mapping) in mappings {
            switch mapping {
            case .success(let cloudIdentifier): result[localIdentifier] = .found(cloudIdentifier.archivalStringValue)
            case .failure(let error): result[localIdentifier] = Self.mapping(for: error)
            }
        }
        return PhotoIdentifierMapping.complete(result, for: localIdentifiers)
    }

    nonisolated private static func mapToLocal(_ strings: [String]) -> [String: PhotoIdentifierMapping] {
        // Key each result by the string that went in. A returned cloud identifier can archive
        // to other text, and two strings can parse to one cloud identifier.
        var stringsByCloudIdentifier: [PHCloudIdentifier: [String]] = [:]
        for string in strings {
            if let cloudIdentifier = PHCloudIdentifier(archivalStringValue: string) {
                stringsByCloudIdentifier[cloudIdentifier, default: []].append(string)
            }
        }
        var result: [String: PhotoIdentifierMapping] = [:]
        if !stringsByCloudIdentifier.isEmpty {
            let mappings = PHPhotoLibrary.shared().localIdentifierMappings(for: Array(stringsByCloudIdentifier.keys))
            for (cloudIdentifier, mapping) in mappings {
                let value: PhotoIdentifierMapping
                switch mapping {
                case .success(let localIdentifier): value = .found(localIdentifier)
                case .failure(let error): value = Self.mapping(for: error)
                }
                for string in stringsByCloudIdentifier[cloudIdentifier] ?? [] {
                    result[string] = value
                }
            }
        }
        let invalidCount = strings.count - stringsByCloudIdentifier.values.reduce(0) { $0 + $1.count }
        if invalidCount > 0 {
            GlistenLog.live.error(
                .photos,
                "A stored Photos cloud identifier is not valid.",
                privateDetail: "count \(invalidCount)"
            )
        }
        // A string that is not a valid cloud identifier has no entry, so it gets `.failed`.
        return PhotoIdentifierMapping.complete(result, for: strings)
    }

    /// A 3201 or 3202 error is a normal result and is not logged. Each other error is logged,
    /// with its description private.
    nonisolated private static func mapping(for error: any Error) -> PhotoIdentifierMapping {
        let error = error as NSError
        let mapping = PhotoIdentifierMapping.failure(
            photosErrorCode: error.domain == PHPhotosErrorDomain ? error.code : nil,
            localIdentifiers: error.userInfo[PHLocalIdentifiersErrorKey] as? [String] ?? []
        )
        if mapping == .failed {
            GlistenLog.live.error(.photos, "A Photos identifier mapping failed.", error: error)
        }
        return mapping
    }

    // MARK: - Smart Albums and Photos (issue #96)

    func smartAlbumSubtype(forAlbum localIdentifier: String) -> Int? {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [localIdentifier],
            options: nil
        ).firstObject, collection.assetCollectionType == .smartAlbum else {
            return nil
        }
        return collection.assetCollectionSubtype.rawValue
    }

    func smartAlbumLocalIdentifier(forSubtype subtype: Int) -> String? {
        guard let collectionSubtype = PHAssetCollectionSubtype(rawValue: subtype) else { return nil }
        return PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: collectionSubtype,
            options: nil
        ).firstObject?.localIdentifier
    }

    func photoExists(localIdentifier: String) -> Bool {
        PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject != nil
    }

    // MARK: - Internal UIImage helpers

    private func loadUIImage(
        for localIdentifier: String,
        targetSize: CGSize,
        contentMode: PHImageContentMode
    ) async -> UIImage? {
        let fetchResult = PHAsset.fetchAssets(
            withLocalIdentifiers: [localIdentifier],
            options: nil
        )

        guard let asset = fetchResult.firstObject else {
            return nil
        }

        return await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: contentMode,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}
