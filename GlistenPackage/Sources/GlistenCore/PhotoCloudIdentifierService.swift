//
//  PhotoCloudIdentifierService.swift
//  Glisten
//
//  TEMPORARY: spike for issue #96 (Photos cloud identifiers). Remove this file when the
//  design for #96 is chosen. See docs/spikes/96-photo-cloud-identifiers.md.
//
//  The seam for the Photos calls of the spike. RealPhotoCloudIdentifierService in the app
//  target calls Photos. FakePhotoCloudIdentifierService is for tests.
//

#if DEBUG_MENU
import Foundation

// MARK: - Service seam

/// The result of one identifier conversion.
public enum PhotoIDOutcome: Equatable, Sendable {
    case found(String)
    /// The text of the mapping error, from `PhotoErrorText`.
    case failed(String)

    public var value: String? {
        if case .found(let value) = self { return value }
        return nil
    }

    public var text: String {
        switch self {
        case .found(let value): value
        case .failed(let error): "ERROR \(error)"
        }
    }
}

/// The results of one batch call to Photos, and the time that the call took.
public struct PhotoIDBatch: Equatable, Sendable {
    /// The outcome for each identifier that went into the batch.
    public var outcomes: [String: PhotoIDOutcome]
    public var milliseconds: Double

    public init(outcomes: [String: PhotoIDOutcome], milliseconds: Double) {
        self.outcomes = outcomes
        self.milliseconds = milliseconds
    }

    public static let empty = PhotoIDBatch(outcomes: [:], milliseconds: 0)

    /// The outcome for an identifier. A missing entry is an error, because Photos must
    /// return one mapping for each identifier.
    public func outcome(for identifier: String) -> PhotoIDOutcome {
        outcomes[identifier] ?? .failed("no mapping returned")
    }
}

/// The Photos calls of the spike. `RealPhotoCloudIdentifierService` in the app target
/// calls Photos. `FakePhotoCloudIdentifierService` is for tests.
@MainActor
public protocol PhotoCloudIdentifierService {
    /// The device model and OS version, for example "iPhone17,1, iOS 26.1".
    func deviceText() -> String
    /// The time now, for the report, for example "2026-11-29T10:40:00Z".
    func timestampText() -> String
    /// The user albums and the smart albums on this device.
    func allAlbums() -> [PhotoAlbumEntry]
    /// The local identifiers of up to `limit` newest photos in the library, for the speed test.
    func newestPhotoLocalIdentifiers(limit: Int) -> [String]
    /// Asks for photo access if it is not determined, then gives the status.
    func authorizationStatusText() async -> String
    /// What the app can tell about iCloud Photos on this device.
    func iCloudPhotosStatusText() -> String
    /// Local identifiers in, cloud identifier strings (`archivalStringValue`) out.
    func cloudIdentifiers(forLocalIdentifiers identifiers: [String]) async -> PhotoIDBatch
    /// Cloud identifier strings in, local identifiers out. Photos can match on the
    /// media content when no synced record is found.
    func localIdentifiers(forCloudIdentifiers identifiers: [String]) async -> PhotoIDBatch
    /// The same as `localIdentifiers(forCloudIdentifiers:)`, but only with records synced by
    /// iCloud Photos. `nil` when the OS does not have the API (before iOS 27).
    func syncedLocalIdentifiers(forCloudIdentifiers identifiers: [String]) async -> PhotoIDBatch?
    /// A short text about the item with this local identifier, for example
    /// `album "Beach"`. `nil` when no album, folder, or photo has the identifier.
    func itemDescription(forLocalIdentifier identifier: String) -> String?
}

public final class FakePhotoCloudIdentifierService: PhotoCloudIdentifierService {
    /// The cloud identifier of each local identifier. Other local identifiers are not found.
    public var cloudIDsByLocalID: [String: String]
    /// The local identifiers that a synced lookup finds. `nil` acts as an OS before iOS 27.
    public var syncedLocalIDs: Set<String>?
    /// The description of each item on this fake device.
    public var itemDescriptions: [String: String]
    public var authorizationText: String
    public var albums: [PhotoAlbumEntry]
    public var newestPhotoIDs: [String]
    public var milliseconds: Double
    /// The identifiers of each batch call, in order.
    public private(set) var batchCalls: [[String]] = []

    public init(
        cloudIDsByLocalID: [String: String] = [:],
        syncedLocalIDs: Set<String>? = nil,
        itemDescriptions: [String: String] = [:],
        authorizationText: String = "Full access",
        albums: [PhotoAlbumEntry] = [],
        newestPhotoIDs: [String] = [],
        milliseconds: Double = 1.5
    ) {
        self.albums = albums
        self.newestPhotoIDs = newestPhotoIDs
        self.cloudIDsByLocalID = cloudIDsByLocalID
        self.syncedLocalIDs = syncedLocalIDs
        self.itemDescriptions = itemDescriptions
        self.authorizationText = authorizationText
        self.milliseconds = milliseconds
    }

    public static let notFoundText = PhotoErrorText.describe(
        domain: PhotoErrorText.photosErrorDomain, code: 3201, localIdentifiers: []
    )

    public func deviceText() -> String { "Fake device" }
    public func timestampText() -> String { "2026-11-29T10:40:00Z" }
    public func allAlbums() -> [PhotoAlbumEntry] { albums }
    public func newestPhotoLocalIdentifiers(limit: Int) -> [String] { Array(newestPhotoIDs.prefix(limit)) }
    public func authorizationStatusText() async -> String { authorizationText }
    public func iCloudPhotosStatusText() -> String { "Unknown" }

    public func cloudIdentifiers(forLocalIdentifiers identifiers: [String]) async -> PhotoIDBatch {
        batchCalls.append(identifiers)
        var outcomes: [String: PhotoIDOutcome] = [:]
        for id in identifiers {
            outcomes[id] = cloudIDsByLocalID[id].map(PhotoIDOutcome.found) ?? .failed(Self.notFoundText)
        }
        return PhotoIDBatch(outcomes: outcomes, milliseconds: milliseconds)
    }

    public func localIdentifiers(forCloudIdentifiers identifiers: [String]) async -> PhotoIDBatch {
        batchCalls.append(identifiers)
        return lookUp(identifiers, allowed: nil)
    }

    public func syncedLocalIdentifiers(forCloudIdentifiers identifiers: [String]) async -> PhotoIDBatch? {
        guard let syncedLocalIDs else { return nil }
        batchCalls.append(identifiers)
        return lookUp(identifiers, allowed: syncedLocalIDs)
    }

    public func itemDescription(forLocalIdentifier identifier: String) -> String? {
        itemDescriptions[identifier]
    }

    private func lookUp(_ identifiers: [String], allowed: Set<String>?) -> PhotoIDBatch {
        var outcomes: [String: PhotoIDOutcome] = [:]
        for cloudID in identifiers {
            let localID = cloudIDsByLocalID.first { $0.value == cloudID }?.key
            if let localID, allowed?.contains(localID) ?? true {
                outcomes[cloudID] = .found(localID)
            } else {
                outcomes[cloudID] = .failed(Self.notFoundText)
            }
        }
        return PhotoIDBatch(outcomes: outcomes, milliseconds: milliseconds)
    }
}

// MARK: - Error text

/// Turns a Photos mapping error into one line of text. The codes come from `PHError.h`.
public enum PhotoErrorText {
    public static let photosErrorDomain = "PHPhotosErrorDomain"

    /// The names of the `PHPhotosError` codes that a mapping can give.
    static let codeNames: [Int: String] = [
        -1: "internalError",
        3072: "userCancelled",
        3114: "libraryVolumeOffline",
        3142: "relinquishingLibraryBundleToWriter",
        3143: "switchingSystemPhotoLibrary",
        3164: "networkAccessRequired",
        3169: "networkError",
        3201: "identifierNotFound",
        3202: "multipleIdentifiersFound",
        3300: "changeNotSupported",
        3301: "operationInterrupted",
        3307: "limitExceeded",
        3310: "accessRestricted",
        3311: "accessUserDenied",
    ]

    /// For example "PHPhotosErrorDomain 3202 multipleIdentifiersFound, 2 matches: A, B".
    /// `localIdentifiers` is the `PHLocalIdentifiersErrorKey` value of the error.
    public static func describe(domain: String, code: Int, localIdentifiers: [String]) -> String {
        var text = "\(domain) \(code)"
        if domain == photosErrorDomain, let name = codeNames[code] {
            text += " \(name)"
        }
        if !localIdentifiers.isEmpty {
            let noun = localIdentifiers.count == 1 ? "match" : "matches"
            text += ", \(localIdentifiers.count) \(noun): " + localIdentifiers.joined(separator: ", ")
        }
        return text
    }
}
#endif
