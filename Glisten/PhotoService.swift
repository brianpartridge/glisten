//
//  PhotoService.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Photos
import UIKit

@MainActor
protocol PhotoService {
    func requestAuthorization() async -> Bool
    func fetchUserAlbums() -> [PHAssetCollection]
    func getAlbumTitle(for identifier: String) -> String?
    func getRandomPhoto(from albumIdentifier: String, viewedIdentifiers: [String], recentlyUsedIdentifiers: [String]) -> PHAsset?
    func loadImage(for asset: PHAsset, targetSize: CGSize, contentMode: PHImageContentMode?) async -> UIImage?
    func loadImage(for localIdentifier: String, targetSize: CGSize, contentMode: PHImageContentMode) async -> UIImage?
    func loadThumbnail(for localIdentifier: String) async -> UIImage?
}

extension PhotoService {
    func loadImage(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
        await loadImage(for: asset, targetSize: targetSize, contentMode: nil)
    }
}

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
        
        // Fetch user-created albums
        let userAlbums = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: nil
        )
        
        userAlbums.enumerateObjects { collection, _, _ in
            let fetchOptions = PHFetchOptions()
            fetchOptions.predicate = NSPredicate(format: "mediaType = %d", PHAssetMediaType.image.rawValue)
            let assets = PHAsset.fetchAssets(in: collection, options: fetchOptions)
            
            // Only include albums with images
            if assets.count > 0 {
                albums.append(collection)
            }
        }
        
        // Also fetch smart albums
        let smartAlbums = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: .any,
            options: nil
        )
        
        smartAlbums.enumerateObjects { collection, _, _ in
            // Include relevant smart albums (Favorites, Recents, etc.)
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
    
    // MARK: - Random Photo
    
    func getRandomPhoto(from albumIdentifier: String, viewedIdentifiers: [String], recentlyUsedIdentifiers: [String]) -> PHAsset? {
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

        // Build dictionary of assets keyed by localIdentifier for O(1) lookup
        var assetsByIdentifier: [String: PHAsset] = [:]
        assets.enumerateObjects { asset, _, _ in
            assetsByIdentifier[asset.localIdentifier] = asset
        }

        let allIdentifiers = Set(assetsByIdentifier.keys)
        let seenIdentifiers = Set(viewedIdentifiers)

        // 1) Prefer assets that have never been used before
        let neverUsedIdentifiers = allIdentifiers.subtracting(seenIdentifiers)
        if let randomNeverUsed = neverUsedIdentifiers.randomElement(),
           let neverUsedAsset = assetsByIdentifier[randomNeverUsed] {
            return neverUsedAsset
        }

        // 2) Fallback: avoid the most recently used half of the identifiers to reduce repeats
        let windowSize = max(1, assets.count / 2)
        let excludedIdentifiers = Set(recentlyUsedIdentifiers.suffix(windowSize))
        let availableIdentifiers = allIdentifiers.subtracting(excludedIdentifiers)

        if let randomIdentifier = availableIdentifiers.randomElement(),
           let randomAsset = assetsByIdentifier[randomIdentifier] {
            return randomAsset
        }

        // If all else fails (e.g., every asset is in the excluded window), return any random asset
        return assetsByIdentifier.randomElement()?.value
    }
    
    // MARK: - Image Loading
    
    func loadImage(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode?
    ) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false
            
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: contentMode ?? .aspectFill,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
    
    func loadImage(
        for localIdentifier: String,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFill
    ) async -> UIImage? {
        print("🔍 Fetching asset with identifier: \(localIdentifier)")
        let fetchResult = PHAsset.fetchAssets(
            withLocalIdentifiers: [localIdentifier],
            options: nil
        )
        
        guard let asset = fetchResult.firstObject else {
            print("❌ No asset found for identifier: \(localIdentifier)")
            return nil
        }
        
        print("✅ Found asset, loading image...")
        let image = await loadImage(for: asset, targetSize: targetSize, contentMode: contentMode)
        print("📷 Image loaded: \(image != nil ? "success" : "failed")")
        return image
    }
    
    // MARK: - Thumbnail Loading
    
    func loadThumbnail(for localIdentifier: String) async -> UIImage? {
        await loadImage(
            for: localIdentifier,
            targetSize: CGSize(width: 200, height: 200),
            contentMode: .aspectFill
        )
    }
}

struct FakePhotoService: PhotoService {
    // Configuration
    var albums: [String: [String]] = [:] // albumId -> asset identifiers
    var authorizationGranted: Bool = true
    // Tracking of image loads (not essential for selection tests)
    var images: [String: UIImage] = [:]

    @MainActor func requestAuthorization() async -> Bool { authorizationGranted }
    @MainActor func fetchUserAlbums() -> [PHAssetCollection] { [] }
    @MainActor func getAlbumTitle(for identifier: String) -> String? { identifier }

    @MainActor func getRandomPhoto(from albumIdentifier: String, viewedIdentifiers: [String], recentlyUsedIdentifiers: [String]) -> PHAsset? {
        // Simulate selection using identifiers only; return a PHAsset placeholder via localIdentifier mapping is not possible without Photos.
        // Instead, return nil here; tests will target selection logic via a helper below.
        return nil
    }

    // Convenience for tests: pure selection with identifiers
    func selectIdentifier(from albumIdentifier: String, viewed: [String], recent: [String]) -> String? {
        guard let all = albums[albumIdentifier], !all.isEmpty else { return nil }
        let allSet = Set(all)
        let seen = Set(viewed)
        let neverUsed = allSet.subtracting(seen)
        if let pick = neverUsed.first { return pick }
        let windowSize = max(1, all.count / 2)
        let excluded = Set(recent.suffix(windowSize))
        let available = allSet.subtracting(excluded)
        return available.first ?? all.first
    }

    @MainActor func loadImage(for asset: PHAsset, targetSize: CGSize, contentMode: PHImageContentMode?) async -> UIImage? { nil }
    @MainActor func loadImage(for localIdentifier: String, targetSize: CGSize, contentMode: PHImageContentMode) async -> UIImage? { images[localIdentifier] }
    @MainActor func loadThumbnail(for localIdentifier: String) async -> UIImage? { images[localIdentifier] }
}

