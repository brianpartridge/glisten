//
//  PhotoCloudIDDiagnostic.swift
//  Glisten
//
//  TEMPORARY: spike for issue #96 (Photos cloud identifiers). Remove this file when the
//  design for #96 is chosen. See docs/spikes/96-photo-cloud-identifiers.md.
//
//  The debug menu section "Photo Cloud IDs" converts the stored Photos local identifiers
//  to cloud identifiers and back, so the owner can compare two devices. The Photos calls are
//  in the app target (RealPhotoCloudIdentifierService). This file has only the logic.
//

#if DEBUG_MENU
import Foundation
import Observation

// MARK: - Test cases

/// The device test cases of docs/spikes/96-photo-cloud-identifiers.md. The owner picks one,
/// so each copied report names its test case.
public struct PhotoCloudIDTestCase: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String

    public static let all: [PhotoCloudIDTestCase] = [
        .init(id: "T1", title: "Baseline"),
        .init(id: "T2", title: "New user album"),
        .init(id: "T3", title: "Profile album on both devices"),
        .init(id: "T4", title: "Smart albums"),
        .init(id: "T5", title: "Shared album"),
        .init(id: "T6", title: "Renamed album"),
        .init(id: "T7", title: "Deleted photo"),
        .init(id: "T8", title: "Limited photo access"),
        .init(id: "T9", title: "Speed"),
        .init(id: "T10", title: "iCloud Photos off"),
    ]
}

// MARK: - Report

/// One album on the device, for the album list.
public struct PhotoAlbumEntry: Equatable, Sendable, Identifiable {
    public var id: String { localID }
    public var localID: String
    public var title: String
    /// For example "user album", "smart album, favorites", or "shared album".
    public var kind: String

    public init(localID: String, title: String, kind: String) {
        self.localID = localID
        self.title = title
        self.kind = kind
    }
}

public struct PhotoCloudIDProfileInput: Equatable, Sendable {
    public var name: String
    public var albumLocalID: String?
    /// The photo identifiers of the newest events, newest first.
    public var eventPhotoLocalIDs: [String]

    public init(name: String, albumLocalID: String?, eventPhotoLocalIDs: [String]) {
        self.name = name
        self.albumLocalID = albumLocalID
        self.eventPhotoLocalIDs = eventPhotoLocalIDs
    }
}

public struct PhotoCloudIDItemReport: Equatable, Sendable, Identifiable {
    public var id: String
    /// "Album", "Event 1" (the newest event), or the album title in the album list.
    public var label: String
    public var localID: String
    /// The `itemDescription` of the local identifier, or "not found on this device".
    public var item: String
    public var cloudID: PhotoIDOutcome
    /// The cloud identifier converted back to a local identifier. `nil` with no cloud ID.
    public var roundTrip: PhotoIDOutcome?
    /// The synced-only conversion back. `nil` with no cloud ID or before iOS 27.
    public var syncedRoundTrip: PhotoIDOutcome?
}

public struct PhotoCloudIDProfileReport: Equatable, Sendable, Identifiable {
    public var id: String { name }
    public var name: String
    public var items: [PhotoCloudIDItemReport]
}

public struct PhotoIDTiming: Equatable, Sendable, Identifiable {
    public var id: String { label }
    public var label: String
    public var count: Int
    public var milliseconds: Double

    public var text: String {
        "\(count) IDs, " + PhotoCloudIDDiagnostic.millisecondsText(milliseconds)
    }
}

public struct PhotoCloudIDReport: Equatable, Sendable {
    public var device: String
    public var timestamp: String
    public var authorization: String
    public var iCloudPhotos: String
    public var timings: [PhotoIDTiming]
    public var profiles: [PhotoCloudIDProfileReport]
    /// Each album on the device. `nil` until "List All Albums".
    public var albums: [PhotoCloudIDItemReport]?
    /// The result of "Resolve Cloud IDs". `nil` until a resolve.
    public var resolved: [PhotoCloudIDResolveResult]?

    /// The plain text report that "Copy Report" puts on the pasteboard.
    public func text(testCaseID: String?) -> String {
        var lines = [
            "Glisten Photo Cloud ID report (issue #96)",
            "Test case: \(testCaseID ?? "none")",
            "Device: \(device)",
            "Time: \(timestamp)",
            "Photo access: \(authorization)",
            "iCloud Photos: \(iCloudPhotos)",
            "",
            "Timing:",
        ]
        lines += timings.map { "- \($0.label): \($0.text)" }
        if profiles.isEmpty {
            lines += ["", "No profiles."]
        }
        for profile in profiles {
            lines += ["", "Profile: \(profile.name)"]
            if profile.items.isEmpty {
                lines.append("  No album and no event photos.")
            }
            lines += Self.itemLines(profile.items)
        }
        if let albums {
            lines += ["", "All albums (\(albums.count)):"]
            lines += Self.itemLines(albums)
        }
        if let resolved {
            lines += ["", "Resolved cloud IDs (\(resolved.count)):"]
            for result in resolved {
                lines.append("  resolve: \(result.cloudID)")
                lines += result.lines.map { "    " + $0 }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func itemLines(_ items: [PhotoCloudIDItemReport]) -> [String] {
        items.flatMap { item in
            ["  \(item.label)"] + PhotoCloudIDDiagnostic.detailLines(for: item).map { "    " + $0 }
        }
    }
}

/// The result of one pasted cloud identifier.
public struct PhotoCloudIDResolveResult: Equatable, Sendable, Identifiable {
    public var id: String { cloudID }
    public var cloudID: String
    public var local: PhotoIDOutcome
    /// The item of the local identifier. `nil` when no local identifier was found.
    public var item: String?
    /// `nil` before iOS 27.
    public var syncedLocal: PhotoIDOutcome?

    public var lines: [String] {
        var lines = ["local: \(local.text)"]
        if let item { lines.append("item: \(item)") }
        if let syncedLocal { lines.append("synced only: \(syncedLocal.text)") }
        return lines
    }
}

public enum PhotoCloudIDDiagnostic {
    /// The number of newest events with a photo that the report checks for each profile.
    public static let eventLimit = 5
    /// The number of newest library photos in the speed test.
    public static let speedTestLimit = 500

    public static let notFoundItemText = "not found on this device"

    /// The report input for each profile: its album, and the photos of its newest events.
    /// `events` gives the events of a profile, newest first. Events with no photo, for
    /// example Streak Keeper events, are skipped.
    public static func profileInputs(
        profiles: [Profile],
        events: (UUID) -> [BrushingEvent]
    ) -> [PhotoCloudIDProfileInput] {
        profiles.map { profile in
            PhotoCloudIDProfileInput(
                name: profile.name,
                albumLocalID: profile.selectedAlbumIdentifier,
                eventPhotoLocalIDs: Array(events(profile.id).compactMap(\.photoLocalIdentifier).prefix(eventLimit))
            )
        }
    }

    public static func millisecondsText(_ milliseconds: Double) -> String {
        String(format: "%.1f ms", milliseconds)
    }

    /// The lines under one item, in the screen and in the report.
    public static func detailLines(for item: PhotoCloudIDItemReport) -> [String] {
        var lines = [
            "local: \(item.localID)",
            "item: \(item.item)",
            "cloud: \(item.cloudID.text)",
        ]
        if let roundTrip = item.roundTrip {
            lines.append("back: \(roundTripText(roundTrip, localID: item.localID))")
        }
        if let synced = item.syncedRoundTrip {
            lines.append("synced back: \(roundTripText(synced, localID: item.localID))")
        }
        return lines
    }

    static func roundTripText(_ outcome: PhotoIDOutcome, localID: String) -> String {
        guard let value = outcome.value else { return outcome.text }
        return value == localID ? "\(value) (same)" : "\(value) (DIFFERENT)"
    }

    /// The cloud identifiers in pasted text. When the text has "cloud: " lines, for example a
    /// whole report from the other device, only those lines count, and error lines are
    /// skipped. Otherwise each line that is not empty is one cloud identifier.
    public static func cloudIDs(inPastedText text: String) -> [String] {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let prefix = "cloud: "
        let reportLines = lines.filter { $0.hasPrefix(prefix) }
        let values = reportLines.isEmpty
            ? lines
            : reportLines.map { String($0.dropFirst(prefix.count)) }.filter { !$0.hasPrefix("ERROR ") }
        return unique(values)
    }

    /// Converts a list of local identifiers to cloud identifiers and back, in batches.
    /// Each batch adds a line to `timings` with the label prefix.
    @MainActor
    static func convert(
        _ localIDs: [String],
        timingPrefix: String,
        service: any PhotoCloudIdentifierService,
        timings: inout [PhotoIDTiming]
    ) async -> ConvertedBatches {
        guard !localIDs.isEmpty else { return ConvertedBatches(cloud: .empty, back: .empty, synced: nil) }
        let cloud = await service.cloudIdentifiers(forLocalIdentifiers: localIDs)
        timings.append(PhotoIDTiming(label: "\(timingPrefix) to cloud", count: localIDs.count, milliseconds: cloud.milliseconds))
        let cloudIDs = unique(localIDs.compactMap { cloud.outcome(for: $0).value })
        guard !cloudIDs.isEmpty else { return ConvertedBatches(cloud: cloud, back: .empty, synced: nil) }
        let back = await service.localIdentifiers(forCloudIdentifiers: cloudIDs)
        timings.append(PhotoIDTiming(label: "\(timingPrefix) back to local", count: cloudIDs.count, milliseconds: back.milliseconds))
        let synced = await service.syncedLocalIdentifiers(forCloudIdentifiers: cloudIDs)
        if let synced {
            timings.append(PhotoIDTiming(label: "\(timingPrefix) back, synced only", count: cloudIDs.count, milliseconds: synced.milliseconds))
        }
        return ConvertedBatches(cloud: cloud, back: back, synced: synced)
    }

    /// The batches of one `convert`: to cloud, back to local, and synced only.
    struct ConvertedBatches {
        var cloud: PhotoIDBatch
        var back: PhotoIDBatch
        var synced: PhotoIDBatch?
    }

    @MainActor
    static func itemReport(
        id: String,
        label: String,
        localID: String,
        batches: ConvertedBatches,
        service: any PhotoCloudIdentifierService
    ) -> PhotoCloudIDItemReport {
        let cloudID = batches.cloud.outcome(for: localID)
        return PhotoCloudIDItemReport(
            id: id,
            label: label,
            localID: localID,
            item: service.itemDescription(forLocalIdentifier: localID) ?? notFoundItemText,
            cloudID: cloudID,
            roundTrip: cloudID.value.map { batches.back.outcome(for: $0) },
            syncedRoundTrip: cloudID.value.flatMap { value in batches.synced.map { $0.outcome(for: value) } }
        )
    }

    /// Converts the album and event identifiers of all profiles in batches: one batch for the
    /// albums and one for the photos, in each direction.
    @MainActor
    public static func makeReport(
        profiles: [PhotoCloudIDProfileInput],
        service: any PhotoCloudIdentifierService
    ) async -> PhotoCloudIDReport {
        let authorization = await service.authorizationStatusText()
        var timings: [PhotoIDTiming] = []
        let albums = await convert(
            unique(profiles.compactMap(\.albumLocalID)),
            timingPrefix: "Profile albums", service: service, timings: &timings
        )
        let photos = await convert(
            unique(profiles.flatMap(\.eventPhotoLocalIDs)),
            timingPrefix: "Event photos", service: service, timings: &timings
        )

        let reports = profiles.enumerated().map { index, profile in
            var items: [PhotoCloudIDItemReport] = []
            if let albumID = profile.albumLocalID {
                items.append(itemReport(id: "\(index)-album", label: "Album", localID: albumID, batches: albums, service: service))
            }
            for (eventIndex, photoID) in profile.eventPhotoLocalIDs.enumerated() {
                items.append(itemReport(id: "\(index)-event-\(eventIndex)", label: "Event \(eventIndex + 1)", localID: photoID, batches: photos, service: service))
            }
            return PhotoCloudIDProfileReport(name: profile.name, items: items)
        }

        return PhotoCloudIDReport(
            device: service.deviceText(),
            timestamp: service.timestampText(),
            authorization: authorization,
            iCloudPhotos: service.iCloudPhotosStatusText(),
            timings: timings,
            profiles: reports
        )
    }

    /// Converts each user album and smart album on the device, in one batch each way.
    @MainActor
    public static func albumList(
        service: any PhotoCloudIdentifierService,
        timings: inout [PhotoIDTiming]
    ) async -> [PhotoCloudIDItemReport] {
        let entries = service.allAlbums()
        let batches = await convert(unique(entries.map(\.localID)), timingPrefix: "All albums", service: service, timings: &timings)
        return entries.map { entry in
            var report = itemReport(id: "album-\(entry.localID)", label: "\"\(entry.title)\"", localID: entry.localID, batches: batches, service: service)
            report.item = entry.kind
            return report
        }
    }

    /// Converts up to `speedTestLimit` newest library photos both ways, and adds the times.
    @MainActor
    public static func speedTest(
        service: any PhotoCloudIdentifierService,
        timings: inout [PhotoIDTiming]
    ) async {
        let ids = service.newestPhotoLocalIdentifiers(limit: speedTestLimit)
        _ = await convert(ids, timingPrefix: "Speed test, newest photos", service: service, timings: &timings)
    }

    /// Converts the cloud identifiers in pasted text from the other device to local identifiers.
    @MainActor
    public static func resolve(
        pastedText: String,
        service: any PhotoCloudIdentifierService,
        timings: inout [PhotoIDTiming]
    ) async -> [PhotoCloudIDResolveResult] {
        let cloudIDs = cloudIDs(inPastedText: pastedText)
        guard !cloudIDs.isEmpty else { return [] }
        let batch = await service.localIdentifiers(forCloudIdentifiers: cloudIDs)
        timings.append(PhotoIDTiming(label: "Resolve pasted to local", count: cloudIDs.count, milliseconds: batch.milliseconds))
        let synced = await service.syncedLocalIdentifiers(forCloudIdentifiers: cloudIDs)
        if let synced {
            timings.append(PhotoIDTiming(label: "Resolve pasted, synced only", count: cloudIDs.count, milliseconds: synced.milliseconds))
        }
        return cloudIDs.map { cloudID in
            let local = batch.outcome(for: cloudID)
            return PhotoCloudIDResolveResult(
                cloudID: cloudID,
                local: local,
                item: local.value.map { service.itemDescription(forLocalIdentifier: $0) ?? notFoundItemText },
                syncedLocal: synced?.outcome(for: cloudID)
            )
        }
    }

    static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
#endif
