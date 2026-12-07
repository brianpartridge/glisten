//
//  PhotoIdentifierBackfill.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

/// Fills and refreshes the cloud identifiers of the album entries and of the event photos
/// (issue #96, phase 4).
///
/// A row from before #96, or from an older app version, has a local identifier and no cloud
/// identifier. A migration cannot call Photos, so the app fills it. Each device fills only the
/// rows whose local identifier resolves on that device, because a local identifier is local to
/// one device.
///
/// The same pass refreshes a cloud identifier: when the local identifier resolves here and its
/// cloud identifier now differs from the stored value, it writes the new value. A cloud
/// identifier that was made with iCloud Photos off can change after the library uploads to
/// iCloud. Only the device that resolves the local identifier writes, so the value does not
/// change back and forth between devices.
///
/// The pass is safe to run again. A row that has the current value gets no write, so a second
/// run writes nothing and iCloud sync sends nothing.
///
/// It never clears a cloud identifier and never changes a local identifier. A mapping that is
/// not `.found` changes nothing. A smart album entry has no cloud identifier, so it is skipped.
public enum PhotoIdentifierBackfill {
    /// One cloud identifier to write.
    public struct Update<ID: Hashable & Sendable>: Equatable, Sendable {
        public let id: ID
        /// The local identifier that the mapping used. The write changes the row only while it
        /// still has this local identifier.
        public let localIdentifier: String
        public let cloudIdentifier: String

        public init(id: ID, localIdentifier: String, cloudIdentifier: String) {
            self.id = id
            self.localIdentifier = localIdentifier
            self.cloudIdentifier = cloudIdentifier
        }
    }

    /// The writes of one pass.
    public struct Updates: Equatable, Sendable {
        public var albums: [Update<ProfileAlbumSelection.ID>] = []
        public var events: [Update<BrushingEvent.ID>] = []

        public var isEmpty: Bool { albums.isEmpty && events.isEmpty }

        public init(albums: [Update<ProfileAlbumSelection.ID>] = [], events: [Update<BrushingEvent.ID>] = []) {
            self.albums = albums
            self.events = events
        }
    }

    /// The rows that the pass checks.
    struct Rows: Sendable {
        var albums: [ProfileAlbumSelection]
        var events: [BrushingEvent]

        /// The local identifiers to map, each one time, in sorted order.
        var localIdentifiers: [String] {
            Set(albums.map(\.localIdentifier) + events.compactMap(\.photoLocalIdentifier)).sorted()
        }
    }

    /// The writes for the rows and the mappings. A pure function.
    ///
    /// A row gets a write when it has a local identifier, its mapping is `.found`, and the
    /// found cloud identifier differs from the stored value. A NULL value is filled, and a
    /// different value is refreshed. A smart album entry gets no write.
    /// - Parameter mappings: The cloud identifier mapping of each local identifier on this device.
    public static func updates(
        albums: [ProfileAlbumSelection],
        events: [BrushingEvent],
        mappings: [String: PhotoIdentifierMapping]
    ) -> Updates {
        var updates = Updates()
        for selection in albums where selection.smartAlbumSubtype == nil {
            guard let cloudIdentifier = mappings[selection.localIdentifier]?.identifier,
                  cloudIdentifier != selection.cloudIdentifier else { continue }
            updates.albums.append(
                Update(id: selection.id, localIdentifier: selection.localIdentifier, cloudIdentifier: cloudIdentifier)
            )
        }
        for event in events {
            guard let localIdentifier = event.photoLocalIdentifier,
                  let cloudIdentifier = mappings[localIdentifier]?.identifier,
                  cloudIdentifier != event.photoCloudIdentifier else { continue }
            updates.events.append(
                Update(id: event.id, localIdentifier: localIdentifier, cloudIdentifier: cloudIdentifier)
            )
        }
        return updates
    }

    /// Runs one pass: one read, one batch mapping, and one write transaction.
    ///
    /// It does nothing without photo access, and it never asks for access. A failed read or
    /// write is logged and changes nothing.
    /// - Returns: The number of rows that changed, or nil when the pass did not run or failed.
    @MainActor
    @discardableResult
    public static func run(
        database: any DatabaseWriter,
        photoService: any PhotoService,
        log: GlistenLog
    ) async -> Int? {
        guard photoService.hasPhotoLibraryAccess() else { return nil }
        let rows = await log.withErrorLogging(.database, "The photo identifier backfill read failed.") {
            try await database.read { db in
                Rows(
                    albums: try ProfileAlbumSelection.where { $0.smartAlbumSubtype.is(nil) }.fetchAll(db),
                    events: try BrushingEvent.where { $0.photoLocalIdentifier.isNot(nil) }.fetchAll(db)
                )
            }
        }
        guard let rows else { return nil }
        let localIdentifiers = rows.localIdentifiers
        guard !localIdentifiers.isEmpty else { return 0 }
        let mappings = await photoService.cloudIdentifiers(forLocalIdentifiers: localIdentifiers)
        let updates = updates(albums: rows.albums, events: rows.events, mappings: mappings)
        guard !updates.isEmpty else { return 0 }
        return database.write(logging: log, "The photo identifier backfill write failed.") { db in
            var changed = 0
            for update in updates.albums {
                let didChange = try AlbumSelectionWrites.setCloudIdentifier(
                    update.cloudIdentifier,
                    of: update.id,
                    localIdentifier: update.localIdentifier,
                    in: db
                )
                if didChange { changed += 1 }
            }
            for update in updates.events {
                let didChange = try EventWrites.setPhotoCloudIdentifier(
                    update.cloudIdentifier,
                    of: update.id,
                    localIdentifier: update.localIdentifier,
                    in: db
                )
                if didChange { changed += 1 }
            }
            return changed
        }
    }
}

/// Runs the backfill each time the app becomes active (issue #96, phase 4). `AppModel` owns it.
///
/// Each time the app becomes active it:
/// 1. Clears the device-only cache of resolved local identifiers, because Photos can change
///    while the app is in the background.
/// 2. Waits for the first sync of this launch to end, so rows from other devices are in the
///    database. `waitForFirstSync` has its own time limit.
/// 3. Runs one pass of `PhotoIdentifierBackfill`.
///
/// When a pass is still running, a new activation clears the cache and starts no second pass.
@MainActor
public final class PhotoIdentifierBackfillRunner {
    private let photoService: any PhotoService
    private let cache: PhotoIdentifierCache?
    private let waitForFirstSync: @MainActor () async -> Void
    private var isRunning = false
    @Dependency(\.defaultDatabase) private var database
    @Dependency(\.glistenLog) private var log

    /// - Parameters:
    ///   - photoService: The Photos service for the mapping and the access check.
    ///   - cache: The cache of resolved local identifiers that the screens share. Nil when
    ///     there is none.
    ///   - waitForFirstSync: Returns when the first sync of this launch ended, when sync does
    ///     not run, or at its time limit.
    public init(
        photoService: any PhotoService,
        cache: PhotoIdentifierCache?,
        waitForFirstSync: @escaping @MainActor () async -> Void
    ) {
        self.photoService = photoService
        self.cache = cache
        self.waitForFirstSync = waitForFirstSync
    }

    /// Call it each time the app becomes active.
    /// - Returns: The number of rows that changed, or nil when no pass ran or the pass failed.
    @discardableResult
    public func appBecameActive() async -> Int? {
        cache?.removeAll()
        guard !isRunning else { return nil }
        isRunning = true
        defer { isRunning = false }
        await waitForFirstSync()
        return await PhotoIdentifierBackfill.run(database: database, photoService: photoService, log: log)
    }
}
