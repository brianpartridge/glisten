//
//  PhotoService.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Photos
import UIKit
import Combine

@MainActor
class PhotoService: ObservableObject {
    @Published var authorizationStatus: PHAuthorizationStatus = .notDetermined
    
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
    
    func getRandomPhoto(from albumIdentifier: String, excluding usedIdentifiers: Set<String> = []) -> PHAsset? {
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
        
        // Use Set operations to find unused identifiers
        let allIdentifiers = Set(assetsByIdentifier.keys)
        let unusedIdentifiers = allIdentifiers.subtracting(usedIdentifiers)
        
        // If we have unused photos, pick from those
        // Otherwise, we've seen all photos, so pick from all photos (reset the cycle)
        let availableIdentifiers = unusedIdentifiers.isEmpty ? allIdentifiers : unusedIdentifiers
        
        // Pick a random identifier and look up the asset
        guard let randomIdentifier = availableIdentifiers.randomElement(),
              let randomAsset = assetsByIdentifier[randomIdentifier] else {
            return nil
        }
        
        return randomAsset
    }
    
    // MARK: - Image Loading
    
    func loadImage(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFill
    ) async -> UIImage? {
        await withCheckedContinuation { continuation in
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

