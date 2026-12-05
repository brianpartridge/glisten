//
//  PhotoIdentifierMapping.swift
//  Glisten
//

import Foundation

/// The result of one Photos identifier mapping, from a local identifier to a cloud identifier
/// or from a cloud identifier to a local identifier (issue #96).
///
/// A local identifier names a photo or an album on one device. A cloud identifier is the
/// `archivalStringValue` of a `PHCloudIdentifier`. It is the same text on each device of
/// the Apple Account, so it can sync. The values are plain strings, so `GlistenCore` does
/// not import Photos.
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
