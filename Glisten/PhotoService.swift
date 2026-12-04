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
