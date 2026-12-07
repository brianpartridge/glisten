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
///
/// A profile from before #96 has its album only in `profiles.selectedAlbumIdentifier`, and no
/// album entry. When that album resolves on this device, the pass adds one entry for it, with
/// the cloud identifier or the smart album subtype and no `createdAt`. So the album resolves on
/// other devices too. The pass adds an entry only while the profile has no entry and still has
/// that album column. Two devices that both resolve the album can each add one entry. The read
/// uses one of them, and the next album save on a device removes each entry that resolves there.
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

    /// The album column of a profile with no album entry, when the album resolves on this
    /// device.
    public struct LegacyAlbum: Equatable, Sendable {
        public let profileID: Profile.ID
        /// The value of `profiles.selectedAlbumIdentifier`.
        public let localIdentifier: String
        /// The smart album subtype on this device, or nil for another album.
        public let smartAlbumSubtype: Int?

        public init(profileID: Profile.ID, localIdentifier: String, smartAlbumSubtype: Int?) {
            self.profileID = profileID
            self.localIdentifier = localIdentifier
            self.smartAlbumSubtype = smartAlbumSubtype
        }
    }

    /// The writes of one pass.
    public struct Updates: Equatable, Sendable {
        public var albums: [Update<ProfileAlbumSelection.ID>] = []
        public var events: [Update<BrushingEvent.ID>] = []
        /// The entries to add for the album columns of profiles from before #96.
        public var newAlbumEntries: [ProfileAlbumSelection] = []

        public var isEmpty: Bool { albums.isEmpty && events.isEmpty && newAlbumEntries.isEmpty }

        public init(
            albums: [Update<ProfileAlbumSelection.ID>] = [],
            events: [Update<BrushingEvent.ID>] = [],
            newAlbumEntries: [ProfileAlbumSelection] = []
        ) {
            self.albums = albums
            self.events = events
            self.newAlbumEntries = newAlbumEntries
        }
    }

    /// The rows that the pass checks.
    struct Rows: Sendable {
        var albums: [ProfileAlbumSelection]
        var events: [BrushingEvent]
        /// The profiles with an album column and no album entry, as (profile, album column).
        var legacyAlbumColumns: [(Profile.ID, String)]
    }

    /// The writes for the rows and the mappings. A pure function.
    ///
    /// A row gets a write when it has a local identifier, its mapping is `.found`, and the
    /// found cloud identifier differs from the stored value. A NULL value is filled, and a
    /// different value is refreshed. A smart album entry gets no write.
    ///
    /// Each legacy album gets a new entry. A smart album gets its subtype and no cloud
    /// identifier. Another album gets its `.found` cloud identifier, or nil, which a later pass
    /// fills.
    /// - Parameters:
    ///   - legacyAlbums: The album columns of profiles with no entry, that resolve on this device.
    ///   - mappings: The cloud identifier mapping of each local identifier on this device.
    ///   - makeID: Gives the id of each new entry.
    public static func updates(
        albums: [ProfileAlbumSelection],
        events: [BrushingEvent],
        legacyAlbums: [LegacyAlbum] = [],
        mappings: [String: PhotoIdentifierMapping],
        makeID: () -> UUID
    ) -> Updates {
        var updates = Updates()
        for legacy in legacyAlbums {
            updates.newAlbumEntries.append(
                ProfileAlbumSelection(
                    id: makeID(),
                    profileID: legacy.profileID,
                    localIdentifier: legacy.localIdentifier,
                    cloudIdentifier: legacy.smartAlbumSubtype == nil ? mappings[legacy.localIdentifier]?.identifier : nil,
                    smartAlbumSubtype: legacy.smartAlbumSubtype,
                    createdAt: nil
                )
            )
        }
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
    /// - Parameter makeID: Gives the id of each new album entry.
    public static func run(
        database: any DatabaseWriter,
        photoService: any PhotoService,
        log: GlistenLog,
        makeID: () -> UUID
    ) async -> Int? {
        guard photoService.hasPhotoLibraryAccess() else { return nil }
        guard let rows = await read(database, log: log) else { return nil }
        let legacyAlbums = rows.legacyAlbumColumns.compactMap { profileID, localIdentifier -> LegacyAlbum? in
            guard photoService.albumAvailability(for: localIdentifier) == .available else { return nil }
            return LegacyAlbum(
                profileID: profileID,
                localIdentifier: localIdentifier,
                smartAlbumSubtype: photoService.smartAlbumSubtype(forAlbum: localIdentifier)
            )
        }
        let localIdentifiers = Set(
            rows.albums.map(\.localIdentifier)
                + rows.events.compactMap(\.photoLocalIdentifier)
                + legacyAlbums.filter { $0.smartAlbumSubtype == nil }.map(\.localIdentifier)
        ).sorted()
        let mappings = await photoService.cloudIdentifiers(forLocalIdentifiers: localIdentifiers)
        let updates = updates(
            albums: rows.albums,
            events: rows.events,
            legacyAlbums: legacyAlbums,
            mappings: mappings,
            makeID: makeID
        )
        guard !updates.isEmpty else { return 0 }
        return database.write(logging: log, "The photo identifier backfill write failed.") { db in
            var changed = 0
            for selection in updates.newAlbumEntries {
                let didInsert = try AlbumSelectionWrites.insertForAlbumColumn(selection, in: db)
                if didInsert { changed += 1 }
            }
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

    /// One read of the rows that the pass checks. A failure is logged and gives nil.
    private static func read(_ database: any DatabaseWriter, log: GlistenLog) async -> Rows? {
        await log.withErrorLogging(.database, "The photo identifier backfill read failed.") {
            try await database.read { db in
                let profilesWithEntries = Set(try ProfileAlbumSelection.select(\.profileID).fetchAll(db))
                let albumColumns = try Profile
                    .where { $0.selectedAlbumIdentifier.isNot(nil) }
                    .select { ($0.id, $0.selectedAlbumIdentifier) }
                    .fetchAll(db)
                return Rows(
                    albums: try ProfileAlbumSelection.where { $0.smartAlbumSubtype.is(nil) }.fetchAll(db),
                    events: try BrushingEvent.where { $0.photoLocalIdentifier.isNot(nil) }.fetchAll(db),
                    legacyAlbumColumns: albumColumns.compactMap { id, album in
                        guard let album, !profilesWithEntries.contains(id) else { return nil }
                        return (id, album)
                    }
                )
            }
        }
    }
}

/// Runs the backfill each time the app becomes active (issue #96, phase 4). `AppModel` owns it.
///
/// Each time the app becomes active it:
/// 1. Clears the device-only cache of resolved local identifiers, because Photos can change
///    while the app is in the background.
/// 2. Waits for the first fetch of this launch to end, so rows from other devices are in the
///    database. `waitForFirstFetch` has its own time limit.
/// 3. Runs one pass of `PhotoIdentifierBackfill`.
///
/// When a pass is still running, a new activation clears the cache and starts no second pass.
@MainActor
public final class PhotoIdentifierBackfillRunner {
    private let photoService: any PhotoService
    private let cache: PhotoIdentifierCache?
    private let waitForFirstFetch: @MainActor () async -> Void
    private var isRunning = false
    @Dependency(\.defaultDatabase) private var database
    @Dependency(\.glistenLog) private var log
    @Dependency(\.uuid) private var uuid

    /// - Parameters:
    ///   - photoService: The Photos service for the mapping and the access check.
    ///   - cache: The cache of resolved local identifiers that the screens share. Nil when
    ///     there is none.
    ///   - waitForFirstFetch: Returns when the first fetch of this launch ended, when sync does
    ///     not run, or at its time limit.
    public init(
        photoService: any PhotoService,
        cache: PhotoIdentifierCache?,
        waitForFirstFetch: @escaping @MainActor () async -> Void
    ) {
        self.photoService = photoService
        self.cache = cache
        self.waitForFirstFetch = waitForFirstFetch
    }

    /// Call it each time the app becomes active.
    /// - Returns: The number of rows that changed, or nil when no pass ran or the pass failed.
    @discardableResult
    public func appBecameActive() async -> Int? {
        cache?.removeAll()
        guard !isRunning else { return nil }
        isRunning = true
        defer { isRunning = false }
        await waitForFirstFetch()
        return await PhotoIdentifierBackfill.run(
            database: database,
            photoService: photoService,
            log: log,
            makeID: { uuid() }
        )
    }
}
