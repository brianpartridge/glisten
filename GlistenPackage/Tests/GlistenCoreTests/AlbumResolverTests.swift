//
//  AlbumResolverTests.swift
//  GlistenCoreTests
//
//  Issue #96, phase 3: which album entry of a profile resolves on this device, and the photo
//  identifiers of events for the no-repeat rule.
//

import Foundation
import Testing
@testable import GlistenCore

@MainActor
struct AlbumResolverTests {
    private let profileID = UUID(-1)

    private func selection(
        _ number: Int,
        local: String,
        cloud: String? = nil,
        smart: Int? = nil,
        createdAt: Date? = nil
    ) -> ProfileAlbumSelection {
        ProfileAlbumSelection(
            id: UUID(-(10 + number)),
            profileID: profileID,
            localIdentifier: local,
            cloudIdentifier: cloud,
            smartAlbumSubtype: smart,
            createdAt: createdAt
        )
    }

    // MARK: - Pure matches

    @Test
    func eachKindOfEntryResolvesByItsOwnRule() {
        let selections = [
            selection(1, local: "smart-on-other-iphone", smart: 203, createdAt: testNow),
            selection(2, local: "album-here", cloud: "cloud-2", createdAt: testNow.addingTimeInterval(-10)),
            selection(3, local: "album-on-other-iphone", cloud: "cloud-3", createdAt: testNow.addingTimeInterval(-20)),
            selection(4, local: "album-gone", cloud: "cloud-4", createdAt: testNow.addingTimeInterval(-30))
        ]

        let matches = AlbumResolver.matches(
            of: selections,
            smartAlbums: [203: "smart-here"],
            availableAlbums: ["album-here"],
            cloudMappings: ["cloud-3": .found("album-3-here"), "cloud-4": .notFound]
        )

        #expect(matches == [
            .init(selectionID: UUID(-11), localIdentifier: "smart-here"),
            .init(selectionID: UUID(-12), localIdentifier: "album-here"),
            .init(selectionID: UUID(-13), localIdentifier: "album-3-here")
        ])
    }

    @Test
    func aSmartAlbumThatThisDeviceDoesNotHaveDoesNotResolveByItsLocalIdentifier() {
        let matches = AlbumResolver.matches(
            of: [selection(1, local: "smart-local", smart: 1000)],
            smartAlbums: [:],
            availableAlbums: ["smart-local"],
            cloudMappings: [:]
        )

        #expect(matches.isEmpty)
    }

    @Test
    func theNewestEntryComesFirstAndAnEntryWithNoTimeComesLast() {
        let selections = [
            selection(1, local: "no-time"),
            selection(2, local: "old", createdAt: testNow.addingTimeInterval(-60)),
            selection(3, local: "new", createdAt: testNow)
        ]

        let matches = AlbumResolver.matches(
            of: selections,
            smartAlbums: [:],
            availableAlbums: ["no-time", "old", "new"],
            cloudMappings: [:]
        )

        #expect(matches.map(\.localIdentifier) == ["new", "old", "no-time"])
    }

    // MARK: - Resolve with Photos

    @Test
    func aCloudIdentifierResolvesAnEntryFromAnotherDevice() async {
        let photos = FakePhotoService(
            albumAvailabilities: ["album-on-other-iphone": .notFound],
            cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-1"]
        )

        let resolution = await AlbumResolver.resolve(
            selections: [selection(1, local: "album-on-other-iphone", cloud: "cloud-1")],
            legacyIdentifier: "album-on-other-iphone",
            photoService: photos
        )

        #expect(resolution == .resolved(localIdentifier: "album-here", selectionID: UUID(-11)))
    }

    @Test
    func theAlbumColumnIsTheFallbackWhenNoEntryResolves() async {
        let photos = FakePhotoService(albumAvailabilities: ["album-on-other-iphone": .notFound])

        let resolution = await AlbumResolver.resolve(
            selections: [selection(1, local: "album-on-other-iphone")],
            legacyIdentifier: "old-album-here",
            photoService: photos
        )

        #expect(resolution == .resolved(localIdentifier: "old-album-here", selectionID: nil))
    }

    @Test
    func noEntryAndNoColumnIsNone() async {
        let resolution = await AlbumResolver.resolve(
            selections: [],
            legacyIdentifier: nil,
            photoService: FakePhotoService()
        )

        #expect(resolution == .none)
        #expect(resolution.availability == nil)
    }

    @Test(arguments: [AlbumAvailability.notFound, .noAccess])
    func noAlbumHereGivesTheAvailabilityOfPhotos(_ availability: AlbumAvailability) async {
        let photos = FakePhotoService(albumAvailabilities: ["album-1": availability, "album-2": availability])

        let resolution = await AlbumResolver.resolve(
            selections: [selection(1, local: "album-2", cloud: "cloud-unknown")],
            legacyIdentifier: "album-1",
            photoService: photos
        )

        #expect(resolution.availability == availability)
        #expect(resolution.localIdentifier == nil)
    }

    @Test
    func aFailedCloudMappingDoesNotSayNotFound() async {
        let photos = FakePhotoService(
            albumAvailabilities: ["album-on-other-iphone": .notFound],
            failedMappings: ["cloud-1": .failed]
        )

        let resolution = await AlbumResolver.resolve(
            selections: [selection(1, local: "album-on-other-iphone", cloud: "cloud-1")],
            legacyIdentifier: "album-on-other-iphone",
            photoService: photos
        )

        #expect(resolution == .noAccess)
    }

    // MARK: - Album change

    @Test
    func aPickedAlbumGetsItsCloudIdentifierAndReplacesOnlyTheEntriesThatResolveHere() async {
        let photos = FakePhotoService(
            albumAvailabilities: ["album-old-here": .available, "album-other-library": .notFound],
            cloudIdentifiersByLocalIdentifier: ["album-new": "cloud-new"]
        )
        let existing = [
            selection(1, local: "album-old-here"),
            selection(2, local: "album-other-library", cloud: "cloud-other")
        ]

        let change = await AlbumSelectionChange.make(
            profileID: profileID,
            albumIdentifier: "album-new",
            existingSelections: existing,
            photoService: photos,
            id: UUID(-20),
            now: testNow
        )

        #expect(change == AlbumSelectionChange(
            selection: ProfileAlbumSelection(
                id: UUID(-20),
                profileID: profileID,
                localIdentifier: "album-new",
                cloudIdentifier: "cloud-new",
                createdAt: testNow
            ),
            replacedSelectionIDs: [UUID(-11)]
        ))
    }

    @Test
    func aPickedSmartAlbumStoresItsSubtypeAndNoCloudIdentifier() async {
        let photos = FakePhotoService(
            cloudIdentifiersByLocalIdentifier: ["favorites-here": "favorites-here"],
            smartAlbumSubtypesByLocalIdentifier: ["favorites-here": 203]
        )

        let change = await AlbumSelectionChange.make(
            profileID: profileID,
            albumIdentifier: "favorites-here",
            existingSelections: [],
            photoService: photos,
            id: UUID(-20),
            now: testNow
        )

        #expect(change.selection.smartAlbumSubtype == 203)
        #expect(change.selection.cloudIdentifier == nil)
    }

    @Test
    func aFailedMappingStoresNoCloudIdentifier() async {
        let photos = FakePhotoService(failedMappings: ["album-new": .failed])

        let change = await AlbumSelectionChange.make(
            profileID: profileID,
            albumIdentifier: "album-new",
            existingSelections: [],
            photoService: photos,
            id: UUID(-20),
            now: testNow
        )

        #expect(change.selection.localIdentifier == "album-new")
        #expect(change.selection.cloudIdentifier == nil)
    }

    // MARK: - Event photos

    @Test
    func theNoRepeatRuleUsesTheCloudIdentifierWhenItMapsHere() {
        let events = [
            BrushingEvent(
                id: UUID(-1001),
                profileID: profileID,
                timestamp: testNow,
                photoLocalIdentifier: "photo-on-other-iphone",
                photoCloudIdentifier: "cloud-a"
            ),
            BrushingEvent(
                id: UUID(-1002),
                profileID: profileID,
                timestamp: testNow,
                photoLocalIdentifier: "photo-b",
                photoCloudIdentifier: "cloud-b"
            ),
            BrushingEvent(id: UUID(-1003), profileID: profileID, timestamp: testNow, photoLocalIdentifier: "photo-c"),
            BrushingEvent(id: UUID(-1004), profileID: profileID, timestamp: testNow)
        ]

        let identifiers = EventPhotoIdentifiers.identifiers(
            of: events,
            cloudMappings: ["cloud-a": .found("photo-a"), "cloud-b": .notFound]
        )

        #expect(identifiers == ["photo-a", "photo-b", "photo-c"])
    }

    @Test
    func eachLocalCopyOfAViewedPhotoCountsAsSeen() {
        let events = [
            BrushingEvent(
                id: UUID(-1005),
                profileID: profileID,
                timestamp: testNow,
                photoLocalIdentifier: "photo-on-other-iphone",
                photoCloudIdentifier: "cloud-a"
            ),
            BrushingEvent(
                id: UUID(-1006),
                profileID: profileID,
                timestamp: testNow,
                photoLocalIdentifier: "photo-c",
                photoCloudIdentifier: "cloud-c"
            )
        ]

        let identifiers = EventPhotoIdentifiers.identifiers(
            of: events,
            cloudMappings: ["cloud-a": .multipleFound(["photo-a2", "photo-a1"]), "cloud-c": .multipleFound([])]
        )

        #expect(identifiers == ["photo-a1", "photo-a2", "photo-c"])
    }

    @Test
    func anEventPhotoWithTwoCopiesHereOpensTheFirstCopy() async {
        let photos = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["photo-a2": "cloud-a", "photo-a1": "cloud-a"])
        let event = BrushingEvent(
            id: UUID(-1007),
            profileID: profileID,
            timestamp: testNow,
            photoLocalIdentifier: "photo-on-other-iphone",
            photoCloudIdentifier: "cloud-a"
        )

        #expect(await photos.photoIdentifierOnThisDevice(for: event) == "photo-a1")
    }

    @Test
    func anEventPhotoFromAnotherDeviceIsFoundByItsCloudIdentifier() async {
        let photos = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["photo-a": "cloud-a", "photo-b": "cloud-b"])
        let fromOtherDevice = BrushingEvent(
            id: UUID(-1008),
            profileID: profileID,
            timestamp: testNow,
            photoLocalIdentifier: "photo-on-other-iphone",
            photoCloudIdentifier: "cloud-a"
        )
        let fromThisDevice = BrushingEvent(
            id: UUID(-1009),
            profileID: profileID,
            timestamp: testNow,
            photoLocalIdentifier: "photo-b",
            photoCloudIdentifier: "cloud-other"
        )
        let gone = BrushingEvent(id: UUID(-1010), profileID: profileID, timestamp: testNow, photoLocalIdentifier: "photo-gone")

        #expect(await photos.photoIdentifierOnThisDevice(for: fromOtherDevice) == "photo-a")
        #expect(await photos.photoIdentifierOnThisDevice(for: fromThisDevice) == "photo-b")
        #expect(await photos.photoIdentifierOnThisDevice(for: gone) == nil)
        #expect(fromOtherDevice.hasPhoto)
        #expect(!BrushingEvent(id: UUID(-1011), profileID: profileID, timestamp: testNow).hasPhoto)
    }
}
