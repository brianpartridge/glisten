//
//  PhotoIdentifierCache.swift
//  Glisten
//

import Foundation

/// The device-only cache of resolved local identifiers (issue #96, phase 4).
///
/// It keeps the local identifier on this device of each cloud identifier that a cloud-to-local
/// mapping resolved. Photos says that a mapping can be very expensive, and the screens map the
/// same cloud identifiers again and again, for example for each thumbnail.
///
/// Rules:
/// - The cache is in memory only, for one app launch. It is never written to the database, to
///   a synced column, or to a file. A local identifier is local to one device, so a synced copy
///   would be wrong on each other device.
/// - It keeps only `.found` and `.multipleFound` results. A `.notFound` or `.failed` result can
///   change, for example when iCloud Photos downloads the photo, so the next read maps again.
/// - `PhotoIdentifierBackfillRunner` clears it each time the app becomes active, because Photos
///   can change while the app is in the background.
/// - `CachingPhotoService` checks that each local identifier of a hit still names a photo or an
///   album on this device before it uses the hit. A photo or an album can be deleted while the
///   app stays open. A hit that fails the check is removed and mapped again.
@MainActor
public final class PhotoIdentifierCache {
    private var localMappingsByCloudIdentifier: [String: PhotoIdentifierMapping] = [:]
    /// Grows at each `removeAll()`. A mapping that started before a clear stores nothing, so
    /// a result from before the clear never comes back into the cache.
    public private(set) var generation = 0

    public init() {}

    /// The number of cached cloud identifiers.
    public var count: Int { localMappingsByCloudIdentifier.count }

    /// The cached mapping of a cloud identifier, or nil.
    public func localMapping(forCloudIdentifier cloudIdentifier: String) -> PhotoIdentifierMapping? {
        localMappingsByCloudIdentifier[cloudIdentifier]
    }

    /// Keeps each result that resolved on this device. Other results are not kept.
    public func store(localMappings: [String: PhotoIdentifierMapping]) {
        for (cloudIdentifier, mapping) in localMappings {
            switch mapping {
            case .found:
                localMappingsByCloudIdentifier[cloudIdentifier] = mapping
            case .multipleFound(let localIdentifiers) where !localIdentifiers.isEmpty:
                localMappingsByCloudIdentifier[cloudIdentifier] = mapping
            case .multipleFound, .notFound, .failed:
                break
            }
        }
    }

    /// Removes the cached mapping of one cloud identifier. The generation does not change.
    public func remove(cloudIdentifier: String) {
        localMappingsByCloudIdentifier[cloudIdentifier] = nil
    }

    public func removeAll() {
        localMappingsByCloudIdentifier.removeAll()
        generation += 1
    }
}

/// A `PhotoService` that answers cloud-to-local mappings from a `PhotoIdentifierCache` (issue
/// #96, phase 4). It maps the cloud identifiers that are not in the cache in one batch, and
/// stores the results. Each other call goes to `base`.
///
/// A hit counts only while each of its local identifiers names a photo or an album on this
/// device. Otherwise the hit is removed and its cloud identifier is mapped again. These checks
/// are fetches by local identifier, which cost much less than a cloud mapping.
///
/// The app wraps each `RealPhotoService` of the screens in it, with one shared cache.
@MainActor
public final class CachingPhotoService: PhotoService {
    public let base: any PhotoService
    public let cache: PhotoIdentifierCache

    public init(base: any PhotoService, cache: PhotoIdentifierCache) {
        self.base = base
        self.cache = cache
    }

    public func localIdentifiers(forCloudIdentifiers cloudIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        var result: [String: PhotoIdentifierMapping] = [:]
        var misses: [String] = []
        for cloudIdentifier in cloudIdentifiers {
            if let mapping = cache.localMapping(forCloudIdentifier: cloudIdentifier) {
                if isOnThisDevice(mapping) {
                    result[cloudIdentifier] = mapping
                } else {
                    cache.remove(cloudIdentifier: cloudIdentifier)
                    misses.append(cloudIdentifier)
                }
            } else {
                misses.append(cloudIdentifier)
            }
        }
        let missed = Set(misses).sorted()
        guard !missed.isEmpty else { return result }
        let generation = cache.generation
        let mapped = await base.localIdentifiers(forCloudIdentifiers: missed)
        // A clear while Photos mapped makes this result older than the clear, so it is not
        // stored. The caller still gets it, because it was current when the caller asked.
        if cache.generation == generation {
            cache.store(localMappings: mapped)
        }
        result.merge(mapped) { cached, _ in cached }
        return result
    }

    /// True when each local identifier of a cached mapping names a photo or an album on this
    /// device. The cache keeps only `.found` and `.multipleFound`, so other cases give false.
    private func isOnThisDevice(_ mapping: PhotoIdentifierMapping) -> Bool {
        let localIdentifiers: [String]
        switch mapping {
        case .found(let localIdentifier): localIdentifiers = [localIdentifier]
        case .multipleFound(let identifiers): localIdentifiers = identifiers
        case .notFound, .failed: return false
        }
        return !localIdentifiers.isEmpty && localIdentifiers.allSatisfy { localIdentifier in
            base.photoExists(localIdentifier: localIdentifier)
                || base.albumAvailability(for: localIdentifier) == .available
        }
    }

    public func requestAuthorization() async -> Bool { await base.requestAuthorization() }
    public func hasPhotoLibraryAccess() -> Bool { base.hasPhotoLibraryAccess() }
    public func getAlbumTitle(for identifier: String) -> String? { base.getAlbumTitle(for: identifier) }
    public func albumAvailability(for identifier: String) -> AlbumAvailability { base.albumAvailability(for: identifier) }
    public func getRandomPhotoIdentifier(
        from albumIdentifier: String,
        viewedIdentifiers: [String],
        recentlyUsedIdentifiers: [String]
    ) -> String? {
        base.getRandomPhotoIdentifier(
            from: albumIdentifier,
            viewedIdentifiers: viewedIdentifiers,
            recentlyUsedIdentifiers: recentlyUsedIdentifiers
        )
    }
    public func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? {
        await base.loadImageData(for: localIdentifier, targetWidth: targetWidth, targetHeight: targetHeight)
    }
    public func loadThumbnailData(for localIdentifier: String) async -> Data? {
        await base.loadThumbnailData(for: localIdentifier)
    }
    public func cloudIdentifiers(forLocalIdentifiers localIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        await base.cloudIdentifiers(forLocalIdentifiers: localIdentifiers)
    }
    public func smartAlbumSubtype(forAlbum localIdentifier: String) -> Int? {
        base.smartAlbumSubtype(forAlbum: localIdentifier)
    }
    public func smartAlbumLocalIdentifier(forSubtype subtype: Int) -> String? {
        base.smartAlbumLocalIdentifier(forSubtype: subtype)
    }
    public func photoExists(localIdentifier: String) -> Bool {
        base.photoExists(localIdentifier: localIdentifier)
    }
}
