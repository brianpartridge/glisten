//
//  EventPhotoIdentifiers.swift
//  Glisten
//

import Foundation

extension BrushingEvent {
    /// The event has a photo, from this device or from another device.
    public var hasPhoto: Bool {
        photoLocalIdentifier != nil || photoCloudIdentifier != nil
    }
}

/// The photos of brushing events on this device (issue #96).
///
/// `photoLocalIdentifier` is local to the device that brushed. `photoCloudIdentifier` is the
/// same text on each device. So the no-repeat rule compares photos by the cloud identifier
/// when it maps on this device, and by the local identifier when it does not.
public enum EventPhotoIdentifiers {
    /// The identifiers of the photo of each event, in the order of `events`, for the no-repeat
    /// rule. An event with a cloud identifier that maps on this device gives that local
    /// identifier. When it maps to more than one copy on this device, the event gives each copy,
    /// so no copy counts as unseen. Each other event gives its local identifier. An event with no
    /// photo gives nothing.
    public static func identifiers(
        of events: [BrushingEvent],
        cloudMappings: [String: PhotoIdentifierMapping]
    ) -> [String] {
        events.flatMap { event -> [String] in
            switch event.photoCloudIdentifier.flatMap({ cloudMappings[$0] }) {
            case .found(let localIdentifier):
                return [localIdentifier]
            case .multipleFound(let localIdentifiers) where !localIdentifiers.isEmpty:
                return localIdentifiers.sorted()
            default:
                return event.photoLocalIdentifier.map { [$0] } ?? []
            }
        }
    }

    /// The identifier of the photo of each event, in the order of `events`. It maps all cloud
    /// identifiers in one batch.
    @MainActor
    public static func identifiers(
        of events: [BrushingEvent],
        photoService: any PhotoService
    ) async -> [String] {
        let cloudIdentifiers = Set(events.compactMap(\.photoCloudIdentifier)).sorted()
        let cloudMappings = await photoService.localIdentifiers(forCloudIdentifiers: cloudIdentifiers)
        return identifiers(of: events, cloudMappings: cloudMappings)
    }
}

extension PhotoService {
    /// The local identifier of an event photo on this device, or `nil`. It tries the local
    /// identifier first. When that photo is not on this device, it maps the cloud identifier.
    /// When the cloud identifier maps to more than one copy, the copies have the same content,
    /// so it gives the first copy in sorted order.
    public func photoIdentifierOnThisDevice(for event: BrushingEvent) async -> String? {
        if let localIdentifier = event.photoLocalIdentifier, photoExists(localIdentifier: localIdentifier) {
            return localIdentifier
        }
        guard let cloudIdentifier = event.photoCloudIdentifier else { return nil }
        switch await localIdentifiers(forCloudIdentifiers: [cloudIdentifier])[cloudIdentifier] {
        case .found(let localIdentifier): return localIdentifier
        case .multipleFound(let localIdentifiers): return localIdentifiers.min()
        case .notFound, .failed, nil: return nil
        }
    }
}
