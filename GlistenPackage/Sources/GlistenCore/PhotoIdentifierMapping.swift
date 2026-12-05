//
//  PhotoIdentifierMapping.swift
//  Glisten
//

import Foundation

/// The result of one Photos identifier mapping, from a local identifier to a cloud identifier
/// or from a cloud identifier to a local identifier (issue #96).
///
/// A local identifier names a photo or an album on one device. A cloud identifier is the
/// `archivalStringValue` of a `PHCloudIdentifier`. The values are plain strings, so
/// `GlistenCore` does not import Photos.
///
/// A `.found` cloud identifier is not always portable. The #96 spike found:
/// - With iCloud Photos on, a photo, a user album, and most shared albums have the same cloud
///   identifier on each device of the Apple Account.
/// - A smart album has no shared cloud identifier. Its cloud identifier is its local
///   identifier, and it is different on each device. Store a smart album by its
///   `PHAssetCollectionSubtype` and find it by the subtype on each device.
/// - With iCloud Photos off, an album cannot match on another device. A photo can match only by
///   its media content.
/// - Some shared albums do not resolve on another device.
///
/// So a caller keeps the local identifier too, and treats `.notFound` on another device as a
/// normal result.
public enum PhotoIdentifierMapping: Equatable, Hashable, Sendable {
    /// The identifier maps to this identifier on this device.
    case found(String)
    /// No item on this device has the identifier (`PHPhotosError` 3201). This is a normal
    /// result for an item that is only on another device.
    case notFound
    /// The cloud identifier matches more than one photo on this device (`PHPhotosError` 3202).
    /// Photos gives this when it falls back to media content matching and two photos have the
    /// same content. The value holds the local identifiers that match, when Photos gives them.
    case multipleFound([String])
    /// The mapping failed for another reason, for example a cloud identifier string that is
    /// not valid, or a transient Photos error. A later mapping can succeed.
    case failed

    /// The mapped identifier, or `nil` when the mapping found no single item.
    public var identifier: String? {
        if case .found(let identifier) = self { return identifier }
        return nil
    }

    /// `PHPhotosError.Code.identifierNotFound`.
    public static let identifierNotFoundCode = 3201
    /// `PHPhotosError.Code.multipleIdentifiersFound`.
    public static let multipleIdentifiersFoundCode = 3202

    /// The mapping for an error of a mapping call.
    /// - Parameters:
    ///   - photosErrorCode: The code when the error is in `PHPhotosErrorDomain`, or `nil` for an
    ///     error in another domain. The caller checks the domain, because the package does not
    ///     import Photos.
    ///   - localIdentifiers: The local identifiers in the `PHLocalIdentifiersErrorKey` of the
    ///     user info, if any.
    public static func failure(photosErrorCode: Int?, localIdentifiers: [String] = []) -> Self {
        switch photosErrorCode {
        case identifierNotFoundCode: return .notFound
        case multipleIdentifiersFoundCode: return .multipleFound(localIdentifiers)
        default: return .failed
        }
    }

    /// A result with exactly one entry for each identifier that was asked for.
    ///
    /// An identifier that `mappings` does not have gets `.failed`, because Photos gave no
    /// answer for it. An entry for an identifier that was not asked for is dropped.
    public static func complete(
        _ mappings: [String: PhotoIdentifierMapping],
        for identifiers: [String]
    ) -> [String: PhotoIdentifierMapping] {
        var result: [String: PhotoIdentifierMapping] = [:]
        for identifier in identifiers {
            result[identifier] = mappings[identifier] ?? .failed
        }
        return result
    }
}
