//
//  PhotoCloudSchemaTests.swift
//  GlistenCoreTests
//
//  The schema for Photos cloud identifiers (issue #96, phase 2): the profileAlbumSelections
//  table and brushingEvents.photoCloudIdentifier.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct PhotoCloudSchemaTests {
    @Dependency(\.defaultDatabase) private var database

    private let profileID = UUID(-1)

    private func addProfile() throws {
        try database.write { db in
            try Profile.insert { Profile(id: profileID, name: "Emma", birthday: testBirthday) }.execute(db)
        }
    }

    @Test
    func albumSelectionsRoundTripEveryColumn() throws {
        try addProfile()
        let selections = [
            ProfileAlbumSelection(
                id: UUID(-11), profileID: profileID, localIdentifier: "album-1", cloudIdentifier: "cloud-1", createdAt: testNow
            ),
            ProfileAlbumSelection(id: UUID(-12), profileID: profileID, localIdentifier: "smart-1", smartAlbumSubtype: 203)
        ]
        try database.write { db in
            try ProfileAlbumSelection.insert { selections }.execute(db)
        }

        let stored = try database.read { try ProfileAlbumSelection.fetchAll($0) }

        #expect(Set(stored.map(\.id)) == [UUID(-11), UUID(-12)])
        #expect(stored.first { $0.id == UUID(-11) } == selections[0])
        #expect(stored.first { $0.id == UUID(-12) } == selections[1])
    }

    @Test
    func deletingAProfileDeletesItsAlbumSelections() throws {
        try addProfile()
        try database.write { db in
            try ProfileAlbumSelection.insert {
                ProfileAlbumSelection(id: UUID(-11), profileID: profileID, localIdentifier: "album-1")
            }
            .execute(db)
            try Profile.find(profileID).delete().execute(db)
        }

        #expect(try database.read { try ProfileAlbumSelection.fetchCount($0) } == 0)
    }

    @Test
    func eventPhotoCloudIdentifierIsStoredAndDefaultsToNil() throws {
        try addProfile()
        try database.write { db in
            try BrushingEvent.insert {
                BrushingEvent(
                    id: UUID(-21), profileID: profileID, timestamp: testNow,
                    photoLocalIdentifier: "photo-1", photoCloudIdentifier: "cloud-photo-1"
                )
                BrushingEvent(id: UUID(-22), profileID: profileID, timestamp: testNow, photoLocalIdentifier: "photo-2")
            }
            .execute(db)
        }

        let events = try database.read { try BrushingEvent.fetchAll($0) }

        #expect(events.first { $0.id == UUID(-21) }?.photoCloudIdentifier == "cloud-photo-1")
        #expect(events.first { $0.id == UUID(-22) }?.photoCloudIdentifier == nil)
    }

    /// A row that an older schema or a column-named insert writes gets NULL.
    @Test
    func anEventInsertWithNamedColumnsLeavesTheCloudIdentifierNull() throws {
        try addProfile()
        try database.write { db in
            try BrushingEvent.insert {
                ($0.id, $0.profileID, $0.timestamp)
            } values: {
                (UUID(-21), profileID, testNow)
            }
            .execute(db)
        }

        let event = try database.read { try BrushingEvent.find(UUID(-21)).fetchOne($0) }

        #expect(event?.photoCloudIdentifier == nil)
    }

    /// SQLite keeps two TEXT ids that differ only in letter case as two rows, but they decode
    /// to one UUID. A staged backup with such rows is rejected.
    @Test
    func stagedAlbumSelectionsRejectARepeatedID() throws {
        try addProfile()
        let id = UUID(-11).uuidString
        let profile = profileID.uuidString.lowercased()
        try database.write { db in
            try #sql("""
                INSERT INTO "profileAlbumSelections" ("id", "profileID", "localIdentifier")
                VALUES (\(bind: id.lowercased()), \(bind: profile), 'album-1'),
                       (\(bind: id.uppercased()), \(bind: profile), 'album-2')
                """)
                .execute(db)
        }

        #expect(throws: RestoreComparison.DuplicateAlbumSelectionID.self) {
            try database.read { try RestoreComparison.albumSelections(in: $0) }
        }
    }

    /// A repeated live id throws, so the restore rolls back and does not trap.
    @Test
    func restoreOfAlbumSelectionsThrowsForARepeatedLiveID() throws {
        try addProfile()
        let id = UUID(-11).uuidString
        let profile = profileID.uuidString.lowercased()
        try database.write { db in
            try #sql("""
                INSERT INTO "profileAlbumSelections" ("id", "profileID", "localIdentifier")
                VALUES (\(bind: id.lowercased()), \(bind: profile), 'album-1'),
                       (\(bind: id.uppercased()), \(bind: profile), 'album-2')
                """)
                .execute(db)
        }

        #expect(throws: RestoreComparison.DuplicateAlbumSelectionID.self) {
            try database.write { try RestoreComparison.restoreAlbumSelections([], in: $0) }
        }
        #expect(try database.read { try ProfileAlbumSelection.fetchCount($0) } == 2)
    }

    @Test
    func stagedAlbumSelectionsAreInIDOrder() throws {
        try addProfile()
        try database.write { db in
            try ProfileAlbumSelection.insert {
                ProfileAlbumSelection(id: UUID(-11), profileID: profileID, localIdentifier: "album-1")
                ProfileAlbumSelection(id: UUID(-12), profileID: profileID, localIdentifier: "album-2")
            }
            .execute(db)
        }

        let selections = try database.read { try RestoreComparison.albumSelections(in: $0) }

        let ids = selections.map { $0.id.uuidString.lowercased() }
        #expect(ids.count == 2)
        #expect(ids == ids.sorted())
    }
}
