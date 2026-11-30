//
//  RealPhotoCloudIdentifierService.swift
//  Glisten
//
//  TEMPORARY: spike for issue #96 (Photos cloud identifiers). Remove this file when the
//  design for #96 is chosen. See docs/spikes/96-photo-cloud-identifiers.md.
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import Photos
import UIKit
import GlistenCore

final class RealPhotoCloudIdentifierService: PhotoCloudIdentifierService {
    func deviceText() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let model = withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(bytes: buffer.prefix { $0 != 0 }, encoding: .utf8) ?? "unknown"
        }
        let device = UIDevice.current
        return "\(model) (\(device.model)), \(device.systemName) \(device.systemVersion)"
    }

    func timestampText() -> String {
        Date().formatted(.iso8601)
    }

    func authorizationStatusText() async -> String {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        switch status {
        case .authorized: return "Full access"
        case .limited: return "Limited access"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not determined"
        @unknown default: return "Unknown status \(status.rawValue)"
        }
    }

    /// The Photos API has no iCloud Photos status. Show the facts that can hint at it.
    func iCloudPhotosStatusText() -> String {
        let shared = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil).count
        let photos = PHAsset.fetchAssets(with: .image, options: nil).count
        return "Unknown. The Photos API has no iCloud Photos status. "
            + "Check Settings > Photos. Shared albums: \(shared). Photos visible to the app: \(photos)."
    }

    func allAlbums() -> [PhotoAlbumEntry] {
        var entries: [PhotoAlbumEntry] = []
        for type in [PHAssetCollectionType.album, .smartAlbum] {
            PHAssetCollection.fetchAssetCollections(with: type, subtype: .any, options: nil)
                .enumerateObjects { collection, _, _ in
                    entries.append(PhotoAlbumEntry(
                        localID: collection.localIdentifier,
                        title: collection.localizedTitle ?? "(no title)",
                        kind: Self.kindText(collection)
                    ))
                }
        }
        return entries
    }

    func newestPhotoLocalIdentifiers(limit: Int) -> [String] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = limit
        var identifiers: [String] = []
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
            identifiers.append(asset.localIdentifier)
        }
        return identifiers
    }

    func itemDescription(forLocalIdentifier identifier: String) -> String? {
        if let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil).firstObject {
            let count = PHAsset.fetchAssets(in: collection, options: nil).count
            return "\(Self.kindText(collection)) \"\(collection.localizedTitle ?? "")\", \(count) items"
        }
        if let list = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [identifier], options: nil).firstObject {
            return "folder \"\(list.localizedTitle ?? "")\""
        }
        if let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject {
            let created = asset.creationDate.map { $0.formatted(.iso8601) } ?? "no date"
            return "photo, created \(created)"
        }
        return nil
    }

    // MARK: - Conversions

    // Photos says that these calls "can be very expensive", so they run off the main actor.

    func cloudIdentifiers(forLocalIdentifiers identifiers: [String]) async -> PhotoIDBatch {
        await Task.detached { Self.toCloud(identifiers) }.value
    }

    func localIdentifiers(forCloudIdentifiers identifiers: [String]) async -> PhotoIDBatch {
        await Task.detached {
            Self.toLocal(identifiers) { PHPhotoLibrary.shared().localIdentifierMappings(for: $0) }
        }.value
    }

    func syncedLocalIdentifiers(forCloudIdentifiers identifiers: [String]) async -> PhotoIDBatch? {
        guard #available(iOS 27, *) else { return nil }
        return await Task.detached {
            Self.toLocal(identifiers) { PHPhotoLibrary.shared().localIdentifierMappings(forSynced: $0) }
        }.value
    }

    nonisolated private static func toCloud(_ identifiers: [String]) -> PhotoIDBatch {
        var mappings: [String: Result<PHCloudIdentifier, any Error>] = [:]
        let elapsed = ContinuousClock().measure {
            mappings = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: identifiers)
        }
        var outcomes: [String: PhotoIDOutcome] = [:]
        for (localID, result) in mappings {
            switch result {
            case .success(let cloudID): outcomes[localID] = .found(cloudID.archivalStringValue)
            case .failure(let error): outcomes[localID] = .failed(errorText(error))
            }
        }
        return PhotoIDBatch(outcomes: outcomes, milliseconds: milliseconds(elapsed))
    }

    nonisolated private static func toLocal(
        _ strings: [String],
        map: ([PHCloudIdentifier]) -> [PHCloudIdentifier: Result<String, any Error>]
    ) -> PhotoIDBatch {
        var outcomes: [String: PhotoIDOutcome] = [:]
        var cloudIDs: [PHCloudIdentifier] = []
        for string in strings {
            if let cloudID = PHCloudIdentifier(archivalStringValue: string) {
                cloudIDs.append(cloudID)
            } else {
                outcomes[string] = .failed("not a valid cloud ID string")
            }
        }
        guard !cloudIDs.isEmpty else { return PhotoIDBatch(outcomes: outcomes, milliseconds: 0) }
        var mappings: [PHCloudIdentifier: Result<String, any Error>] = [:]
        let elapsed = ContinuousClock().measure { mappings = map(cloudIDs) }
        for (cloudID, result) in mappings {
            // Key by the string that went in. The returned key can archive to other text.
            let key = strings.first { PHCloudIdentifier(archivalStringValue: $0) == cloudID }
                ?? cloudID.archivalStringValue
            switch result {
            case .success(let localID): outcomes[key] = .found(localID)
            case .failure(let error): outcomes[key] = .failed(errorText(error))
            }
        }
        return PhotoIDBatch(outcomes: outcomes, milliseconds: milliseconds(elapsed))
    }

    nonisolated private static func errorText(_ error: any Error) -> String {
        let error = error as NSError
        return PhotoErrorText.describe(
            domain: error.domain,
            code: error.code,
            localIdentifiers: error.userInfo[PHLocalIdentifiersErrorKey] as? [String] ?? []
        )
    }

    nonisolated private static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }

    private static let subtypeNames: [PHAssetCollectionSubtype: String] = [
        .albumRegular: "user album",
        .albumCloudShared: "shared album",
        .albumSyncedAlbum: "synced album",
        .albumImported: "imported album",
        .albumMyPhotoStream: "my photo stream",
        .smartAlbumFavorites: "smart album favorites",
        .smartAlbumUserLibrary: "smart album library",
        .smartAlbumRecentlyAdded: "smart album recently added",
        .smartAlbumScreenshots: "smart album screenshots",
        .smartAlbumSelfPortraits: "smart album selfies",
    ]

    private static func kindText(_ collection: PHAssetCollection) -> String {
        let subtype = collection.assetCollectionSubtype
        if let name = subtypeNames[subtype] { return name }
        let type = collection.assetCollectionType == .smartAlbum ? "smart album" : "album"
        return "\(type) subtype \(subtype.rawValue)"
    }
}
#endif
