//
//  AlbumResolution.swift
//  Glisten
//

import Foundation

/// The album of a profile on this device (issue #96).
public enum AlbumResolution: Equatable, Sendable {
    /// The profile has no album entry and no old album identifier.
    case none
    /// The album on this device. `selectionID` is the entry that resolved, or `nil` when only
    /// the old `profiles.selectedAlbumIdentifier` column resolved.
    case resolved(localIdentifier: String, selectionID: ProfileAlbumSelection.ID?)
    /// Full photo access is on, and no stored album is on this device.
    case notFound
    /// The app cannot tell if the album is on this device: it cannot read the album list, or a
    /// cloud identifier mapping failed for a reason that a later mapping can fix.
    case noAccess

    /// The local identifier of the album on this device, or `nil`.
    public var localIdentifier: String? {
        if case .resolved(let localIdentifier, _) = self { return localIdentifier }
        return nil
    }

    /// The availability for the "Choose <name>'s album on this iPhone" message. `nil` when the
    /// profile has no album.
    public var availability: AlbumAvailability? {
        switch self {
        case .none: nil
        case .resolved: .available
        case .notFound: .notFound
        case .noAccess: .noAccess
        }
    }
}

/// Finds the album entries of a profile that resolve on this device (issue #96).
///
/// An entry resolves on this device when:
/// - it is a smart album, and this device has a smart album with the same subtype;
/// - or it is another album, and its local identifier names an album on this device;
/// - or it is another album, and its cloud identifier maps to an album on this device.
///
/// When more than one entry resolves, the newest entry wins. An entry with no `createdAt` is
/// older than each entry with one. When no entry resolves, the old
/// `profiles.selectedAlbumIdentifier` column is the fallback, because a profile from before
/// #96, or from an older app version, has only that column.
public enum AlbumResolver {
    /// One entry that resolves on this device.
    public struct Match: Equatable, Sendable {
        public let selectionID: ProfileAlbumSelection.ID
        /// The local identifier of the album on this device.
        public let localIdentifier: String

        public init(selectionID: ProfileAlbumSelection.ID, localIdentifier: String) {
            self.selectionID = selectionID
            self.localIdentifier = localIdentifier
        }
    }

    /// The entries that resolve on this device, the newest first. A pure function of what
    /// Photos said about each identifier.
    /// - Parameters:
    ///   - smartAlbums: The local identifier on this device of each smart album subtype that
    ///     the entries name and that this device has.
    ///   - availableAlbums: The local identifiers that name an album on this device.
    ///   - cloudMappings: The mapping of each cloud identifier of the entries.
    public static func matches(
        of selections: [ProfileAlbumSelection],
        smartAlbums: [Int: String],
        availableAlbums: Set<String>,
        cloudMappings: [String: PhotoIdentifierMapping]
    ) -> [Match] {
        newestFirst(selections).compactMap { selection in
            if let subtype = selection.smartAlbumSubtype {
                return smartAlbums[subtype].map { Match(selectionID: selection.id, localIdentifier: $0) }
            }
            if availableAlbums.contains(selection.localIdentifier) {
                return Match(selectionID: selection.id, localIdentifier: selection.localIdentifier)
            }
            if let cloudIdentifier = selection.cloudIdentifier,
               let localIdentifier = cloudMappings[cloudIdentifier]?.identifier {
                return Match(selectionID: selection.id, localIdentifier: localIdentifier)
            }
            return nil
        }
    }

    /// The entries, the newest first. Entries with no `createdAt` come last. Equal times sort
    /// by id, so the order does not depend on the read order.
    static func newestFirst(_ selections: [ProfileAlbumSelection]) -> [ProfileAlbumSelection] {
        selections.sorted { lhs, rhs in
            switch (lhs.createdAt, rhs.createdAt) {
            case let (left?, right?) where left != right: return left > right
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }

    /// The entries that resolve on this device, the newest first. It maps all cloud identifiers
    /// in one batch, and only those of entries that do not resolve by their local identifier.
    @MainActor
    public static func matches(
        of selections: [ProfileAlbumSelection],
        photoService: any PhotoService
    ) async -> [Match] {
        await lookUp(selections, photoService: photoService).matches
    }

    /// The matches, and whether a cloud identifier mapping failed with `.failed`.
    @MainActor
    static func lookUp(
        _ selections: [ProfileAlbumSelection],
        photoService: any PhotoService
    ) async -> (matches: [Match], mappingFailed: Bool) {
        var smartAlbums: [Int: String] = [:]
        var availableAlbums: Set<String> = []
        var cloudIdentifiers: [String] = []
        for selection in selections {
            if let subtype = selection.smartAlbumSubtype {
                smartAlbums[subtype] = photoService.smartAlbumLocalIdentifier(forSubtype: subtype)
            } else if photoService.albumAvailability(for: selection.localIdentifier) == .available {
                availableAlbums.insert(selection.localIdentifier)
            } else if let cloudIdentifier = selection.cloudIdentifier {
                cloudIdentifiers.append(cloudIdentifier)
            }
        }
        let cloudMappings = await photoService.localIdentifiers(forCloudIdentifiers: Array(Set(cloudIdentifiers)).sorted())
        let matches = matches(
            of: selections,
            smartAlbums: smartAlbums,
            availableAlbums: availableAlbums,
            cloudMappings: cloudMappings
        )
        return (matches, cloudMappings.values.contains(.failed))
    }

    /// The album of a profile on this device.
    /// - Parameters:
    ///   - selections: The album entries of the profile.
    ///   - legacyIdentifier: The old `profiles.selectedAlbumIdentifier` value.
    @MainActor
    public static func resolve(
        selections: [ProfileAlbumSelection],
        legacyIdentifier: String?,
        photoService: any PhotoService
    ) async -> AlbumResolution {
        let lookUp = await lookUp(selections, photoService: photoService)
        if let match = lookUp.matches.first {
            return .resolved(localIdentifier: match.localIdentifier, selectionID: match.selectionID)
        }
        var checked: [String] = []
        if let legacyIdentifier {
            if photoService.albumAvailability(for: legacyIdentifier) == .available {
                return .resolved(localIdentifier: legacyIdentifier, selectionID: nil)
            }
            checked.append(legacyIdentifier)
        }
        checked += selections.map(\.localIdentifier)
        guard let probe = checked.first else { return .none }
        // A failed mapping says nothing about the album, so the screen asks for no new album.
        if lookUp.mappingFailed { return .noAccess }
        // `.notFound` needs full photo access. With limited or no access, the album list can
        // be incomplete, so the answer is `.noAccess`.
        return photoService.albumAvailability(for: probe) == .noAccess ? .noAccess : .notFound
    }
}

/// A new album choice and the entries that it replaces, for one write transaction.
/// `AlbumSelectionWrites.apply(_:to:in:)` inserts the new entry for a profile. The profile is an
/// argument there, because a new profile gets its id only when it is inserted.
public struct AlbumSelectionChange: Equatable, Sendable {
    /// The local identifier of the album on this device.
    public var localIdentifier: String
    /// The cloud identifier of the album. `nil` for a smart album, or when the mapping failed.
    public var cloudIdentifier: String?
    /// The subtype of a smart album. `nil` for other albums.
    public var smartAlbumSubtype: Int?
    /// When the user picked the album.
    public var createdAt: Date?
    /// The entries that resolve on this device. The save removes them. Entries that resolve
    /// only on another device stay, so each device or library keeps its own album.
    public var replacedSelectionIDs: [ProfileAlbumSelection.ID]

    public init(
        localIdentifier: String,
        cloudIdentifier: String? = nil,
        smartAlbumSubtype: Int? = nil,
        createdAt: Date?,
        replacedSelectionIDs: [ProfileAlbumSelection.ID]
    ) {
        self.localIdentifier = localIdentifier
        self.cloudIdentifier = cloudIdentifier
        self.smartAlbumSubtype = smartAlbumSubtype
        self.createdAt = createdAt
        self.replacedSelectionIDs = replacedSelectionIDs
    }

    /// Makes the change for an album that the user picked on this device. It asks Photos for
    /// the cloud identifier and the smart album subtype, and finds the entries that resolve on
    /// this device. A smart album gets no cloud identifier, because its cloud identifier is
    /// different on each device. When the mapping fails, the cloud identifier is `nil`.
    @MainActor
    public static func make(
        albumIdentifier: String,
        existingSelections: [ProfileAlbumSelection],
        photoService: any PhotoService,
        now: Date
    ) async -> AlbumSelectionChange {
        let subtype = photoService.smartAlbumSubtype(forAlbum: albumIdentifier)
        var cloudIdentifier: String?
        if subtype == nil {
            cloudIdentifier = await photoService.cloudIdentifiers(forLocalIdentifiers: [albumIdentifier])[albumIdentifier]?.identifier
        }
        let replaced = await AlbumResolver.matches(of: existingSelections, photoService: photoService).map(\.selectionID)
        return AlbumSelectionChange(
            localIdentifier: albumIdentifier,
            cloudIdentifier: cloudIdentifier,
            smartAlbumSubtype: subtype,
            createdAt: now,
            replacedSelectionIDs: replaced
        )
    }
}
