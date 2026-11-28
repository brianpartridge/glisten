//
//  PhotoService.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import GlistenCore
import os
import Photos
import UIKit

@Observable
final class RealPhotoService: PhotoService {
    var authorizationStatus: PHAuthorizationStatus = .notDetermined

    /// The album that holds the generated images that brushes saved. Seed choice skips its
    /// photos, and the album list does not show it.
    static let generatedAlbumTitle = "Glisten Pictures"
    private static let generatedAlbumKey = "generatedImagesAlbumIdentifier"

    init() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    /// The album of generated images, or nil before the first save or after the user deleted it.
    private var generatedAlbum: PHAssetCollection? {
        guard let identifier = UserDefaults.standard.string(forKey: Self.generatedAlbumKey) else { return nil }
        return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil).firstObject
    }

    /// The identifiers of all photos in the album of generated images.
    private var generatedPhotoIdentifiers: Set<String> {
        guard let album = generatedAlbum else { return [] }
        var identifiers: Set<String> = []
        PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in
            identifiers.insert(asset.localIdentifier)
        }
        return identifiers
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

        let generatedAlbumIdentifier = generatedAlbum?.localIdentifier
        userAlbums.enumerateObjects { collection, _, _ in
            guard collection.localIdentifier != generatedAlbumIdentifier else { return }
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

    // MARK: - Random Photo

    func getRandomPhotoIdentifier(
        from albumIdentifier: String,
        viewedIdentifiers: [String],
        recentlyUsedIdentifiers: [String],
        excludedIdentifiers: [String]
    ) -> String? {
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

        for identifier in Set(excludedIdentifiers).union(generatedPhotoIdentifiers) {
            assetsByIdentifier[identifier] = nil
        }
        guard !assetsByIdentifier.isEmpty else { return nil }

        let allIdentifiers = Set(assetsByIdentifier.keys)
        let seenIdentifiers = Set(viewedIdentifiers)

        let neverUsedIdentifiers = allIdentifiers.subtracting(seenIdentifiers)
        if let randomNeverUsed = neverUsedIdentifiers.randomElement() {
            return randomNeverUsed
        }

        let windowSize = max(1, assetsByIdentifier.count / 2)
        let excludedIdentifiers = Set(recentlyUsedIdentifiers.suffix(windowSize))
        let availableIdentifiers = allIdentifiers.subtracting(excludedIdentifiers)

        if let randomIdentifier = availableIdentifiers.randomElement() {
            return randomIdentifier
        }

        return assetsByIdentifier.randomElement()?.key
    }

    func photoIdentifiers(inAlbum albumIdentifier: String) -> [String] {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [albumIdentifier],
            options: nil
        ).firstObject else {
            return []
        }
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "mediaType = %d", PHAssetMediaType.image.rawValue)
        var identifiers: [String] = []
        PHAsset.fetchAssets(in: collection, options: fetchOptions).enumerateObjects { asset, _, _ in
            identifiers.append(asset.localIdentifier)
        }
        return identifiers
    }

    // MARK: - Image Loading

    func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? {
        let image = await loadUIImage(for: localIdentifier, targetSize: CGSize(width: targetWidth, height: targetHeight), contentMode: .aspectFill)
        return image?.jpegData(compressionQuality: 0.8)
    }

    func loadThumbnailData(for localIdentifier: String) async -> Data? {
        let image = await loadUIImage(for: localIdentifier, targetSize: CGSize(width: 200, height: 200), contentMode: .aspectFill)
        return image?.jpegData(compressionQuality: 0.8)
    }

    // MARK: - Saving

    /// Saves the image, and adds it to the album of generated images. The first save creates
    /// the album.
    func saveImageToLibrary(_ imageData: Data) async -> String? {
        let identifiers = OSAllocatedUnfairLock<(photo: String?, newAlbum: String?)>(initialState: (nil, nil))
        let albumIdentifier = generatedAlbum?.localIdentifier
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: imageData, options: nil)
                guard let photo = request.placeholderForCreatedAsset else { return }
                let album = albumIdentifier.flatMap {
                    PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [$0], options: nil).firstObject
                }
                if let album {
                    PHAssetCollectionChangeRequest(for: album)?.addAssets([photo] as NSArray)
                    identifiers.withLock { $0.photo = photo.localIdentifier }
                } else {
                    let albumRequest = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(
                        withTitle: Self.generatedAlbumTitle
                    )
                    albumRequest.addAssets([photo] as NSArray)
                    let newAlbum = albumRequest.placeholderForCreatedAssetCollection.localIdentifier
                    identifiers.withLock { $0 = (photo.localIdentifier, newAlbum) }
                }
            }
            let result = identifiers.withLock { $0 }
            if let newAlbum = result.newAlbum {
                UserDefaults.standard.set(newAlbum, forKey: Self.generatedAlbumKey)
            }
            return result.photo
        } catch {
            return nil
        }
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
