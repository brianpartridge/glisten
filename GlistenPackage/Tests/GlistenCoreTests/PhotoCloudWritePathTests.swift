//
//  PhotoCloudWritePathTests.swift
//  GlistenCoreTests
//
//  Issue #96, phase 3: the profile save and the brush save write the cloud identifiers, and
//  the screens find an album or a photo of another device by them.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct PhotoCloudWritePathTests {
    private let emmaID = UUID(-1)

    private func storedSelections() throws -> [ProfileAlbumSelection] {
        try currentDatabase.read { db in try ProfileAlbumSelection.order(by: \.localIdentifier).fetchAll(db) }
    }

    private func storedEvents() throws -> [BrushingEvent] {
        try currentDatabase.read { db in try BrushingEvent.forProfile(emmaID).fetchAll(db) }
    }

    private func insertSelections(_ selections: [ProfileAlbumSelection]) throws {
        try currentDatabase.write { db in try ProfileAlbumSelection.insert { selections }.execute(db) }
    }

    private func addEmma(album: String?) -> (ProfileManager, Profile) {
        let manager = ProfileManager()
        let profile = Profile(id: emmaID, name: "Emma", birthday: testBirthday, selectedAlbumIdentifier: album)
        manager.addProfile(profile)
        return (manager, profile)
    }

    // MARK: - Profile save

    @Test
    func creatingAProfileWritesTheAlbumColumnAndOneAlbumEntry() async throws {
        let manager = ProfileManager()
        let photos = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-1"])
        let model = ProfileCreationViewModel(profileManager: manager, dismiss: {}, photoService: photos)
        model.state.name = "Emma"
        model.imageSelected(Data("avatar".utf8))
        model.albumSelected(identifier: "album-here", title: "Brushing")

        await model.saveButtonTapped()

        let profile = try #require(manager.profiles.first)
        #expect(profile.selectedAlbumIdentifier == "album-here")
        let selection = try #require(try storedSelections().first)
        #expect(try storedSelections().count == 1)
        #expect(selection.profileID == profile.id)
        #expect(selection.localIdentifier == "album-here")
        #expect(selection.cloudIdentifier == "cloud-1")
        #expect(selection.smartAlbumSubtype == nil)
        #expect(selection.createdAt == testNow)
    }

    @Test
    func editingWithANewAlbumReplacesOnlyTheEntryThatResolvesHere() async throws {
        let (manager, profile) = addEmma(album: "album-old-here")
        try insertSelections([
            ProfileAlbumSelection(id: UUID(-11), profileID: emmaID, localIdentifier: "album-old-here"),
            ProfileAlbumSelection(id: UUID(-12), profileID: emmaID, localIdentifier: "album-other-library", cloudIdentifier: "cloud-other")
        ])
        let photos = FakePhotoService(
            albumAvailabilities: ["album-other-library": .notFound],
            cloudIdentifiersByLocalIdentifier: ["album-new": "cloud-new"]
        )
        let model = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: {},
            photoService: photos
        )

        model.albumSelected(identifier: "album-new", title: "Beach")
        await model.saveButtonTapped()

        let selections = try storedSelections()
        #expect(selections.map(\.localIdentifier) == ["album-new", "album-other-library"])
        #expect(selections.first?.cloudIdentifier == "cloud-new")
        #expect(manager.getProfile(by: emmaID)?.selectedAlbumIdentifier == "album-new")
    }

    @Test
    func editingWithNoNewAlbumWritesNoAlbumEntry() async throws {
        let (manager, profile) = addEmma(album: "album-here")
        let model = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: {},
            photoService: FakePhotoService(cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-1"])
        )

        model.state.name = "Emma B"
        await model.saveButtonTapped()

        #expect(try storedSelections().isEmpty)
        #expect(manager.getProfile(by: emmaID)?.selectedAlbumIdentifier == "album-here")
    }

    @Test
    func savingAProfileThatWasDeletedWritesNoAlbumEntry() async throws {
        let (manager, profile) = addEmma(album: nil)
        let model = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: {},
            photoService: FakePhotoService()
        )
        manager.deleteProfile(profile)

        model.albumSelected(identifier: "album-new", title: "Beach")
        await model.saveButtonTapped()

        #expect(try storedSelections().isEmpty)
        #expect(manager.getProfile(by: emmaID) == nil)
    }

    @Test
    func cancelAndAnAlbumPickDoNothingWhileASaveRuns() {
        let (manager, profile) = addEmma(album: "album-here")
        var dismissed = false
        let model = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: { dismissed = true },
            photoService: FakePhotoService()
        )
        model.state.isSaving = true

        model.cancelButtonTapped()
        model.albumSelected(identifier: "album-new", title: "Beach")

        #expect(!dismissed)
        #expect(model.state.selectedAlbumIdentifier == "album-here")
    }

    @Test
    func theEditScreenShowsAnAlbumThatOnlyTheCloudIdentifierFinds() async throws {
        let (manager, profile) = addEmma(album: "album-on-other-iphone")
        try insertSelections([
            ProfileAlbumSelection(
                id: UUID(-11),
                profileID: emmaID,
                localIdentifier: "album-on-other-iphone",
                cloudIdentifier: "cloud-1"
            )
        ])
        let photos = FakePhotoService(
            albumAvailabilities: ["album-on-other-iphone": .notFound],
            cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-1"]
        )
        let model = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: {},
            albumTitleProvider: { photos.getAlbumTitle(for: $0) },
            albumAvailabilityProvider: { photos.albumAvailability(for: $0) },
            photoService: photos
        )
        #expect(model.state.albumNotOnThisDevice)

        await model.viewAppeared()

        #expect(!model.state.albumNotOnThisDevice)
        #expect(model.state.selectedAlbumTitle == "album-here")
        // The column keeps its value, because older app versions read it.
        #expect(model.state.selectedAlbumIdentifier == "album-on-other-iphone")
    }

    // MARK: - Profile screen

    @Test
    func theProfileScreenAsksForNoAlbumWhenTheCloudIdentifierFindsIt() async throws {
        let (manager, _) = addEmma(album: "album-on-other-iphone")
        try insertSelections([
            ProfileAlbumSelection(
                id: UUID(-11),
                profileID: emmaID,
                localIdentifier: "album-on-other-iphone",
                cloudIdentifier: "cloud-1"
            )
        ])
        let photos = FakePhotoService(
            albumAvailabilities: ["album-on-other-iphone": .notFound],
            cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-1"]
        )
        let model = ProfileDetailViewModel(profileManager: manager, profileId: emmaID, photoService: photos)
        try await model.$albumSelections.load()

        await model.albumCheckNeeded()

        #expect(!model.state.statusMessages.contains { $0.id == "albumNotFound" })
    }

    @Test
    func aNewAlbumEntryChangesTheAlbumCheckKey() async throws {
        let (manager, _) = addEmma(album: "album-on-other-iphone")
        let photos = FakePhotoService(albumAvailabilities: ["album-on-other-iphone": .notFound])
        let model = ProfileDetailViewModel(profileManager: manager, profileId: emmaID, photoService: photos)
        await model.albumCheckNeeded()
        #expect(model.state.statusMessages.contains { $0.id == "albumNotFound" })
        let keyBefore = model.albumCheckKey

        try insertSelections([ProfileAlbumSelection(id: UUID(-11), profileID: emmaID, localIdentifier: "album-here")])
        try await model.$albumSelections.load()

        #expect(model.albumCheckKey != keyBefore)
        // The old result does not count for the new input.
        #expect(!model.state.statusMessages.contains { $0.id == "albumNotFound" })
        await model.albumCheckNeeded()
        #expect(!model.state.statusMessages.contains { $0.id == "albumNotFound" })
    }

    @Test
    func aCancelledAlbumCheckPublishesNothing() async {
        let (manager, _) = addEmma(album: "album-on-other-iphone")
        let photos = FakePhotoService(albumAvailabilities: ["album-on-other-iphone": .notFound])
        let model = ProfileDetailViewModel(profileManager: manager, profileId: emmaID, photoService: photos)

        // The task starts only when the test waits, so it is cancelled before it runs.
        let check = Task { await model.albumCheckNeeded() }
        check.cancel()
        await check.value

        #expect(!model.state.statusMessages.contains { $0.id == "albumNotFound" })
    }

    @Test
    func tappingAPhotoFromAnotherDeviceOpensItsLocalCopy() async {
        let (manager, _) = addEmma(album: nil)
        let photos = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["photo-a": "cloud-a"])
        let model = ProfileDetailViewModel(profileManager: manager, profileId: emmaID, photoService: photos)
        let event = BrushingEvent(
            profileID: emmaID,
            timestamp: testNow,
            photoLocalIdentifier: "photo-on-other-iphone",
            photoCloudIdentifier: "cloud-a"
        )

        await model.photoTapped(event)

        #expect(model.state.fullscreenPhotoIdentifier == "photo-a")
    }

    // MARK: - Brush

    @Test
    func aBrushUsesTheAlbumOfTheCloudIdentifierAndSavesThePhotoCloudIdentifier() async throws {
        let (manager, profile) = addEmma(album: "album-on-other-iphone")
        try insertSelections([
            ProfileAlbumSelection(
                id: UUID(-11),
                profileID: emmaID,
                localIdentifier: "album-on-other-iphone",
                cloudIdentifier: "cloud-album"
            )
        ])
        // Photo A was seen on the other iPhone. Its event has the local identifier of that
        // iPhone, so only the cloud identifier says that it is photo A here.
        insertEvent(BrushingEvent(
            id: UUID(-21),
            profileID: emmaID,
            timestamp: testNow.addingTimeInterval(-3600),
            photoLocalIdentifier: "photo-a-on-other-iphone",
            photoCloudIdentifier: "cloud-a"
        ))
        let photos = FakePhotoService(
            imageData: Data([1, 2, 3]),
            albumAvailabilities: ["album-on-other-iphone": .notFound],
            cloudIdentifiersByLocalIdentifier: [
                "album-here": "cloud-album",
                "photo-a": "cloud-a",
                "photo-b": "cloud-b"
            ],
            photosByAlbum: ["album-here": ["photo-a", "photo-b"]]
        )
        let model = BrushingActivityViewModel(
            profileManager: manager,
            profile: profile,
            photoService: photos,
            dismiss: {},
            brushingDuration: 5
        )

        await model.loadPhoto()
        model.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(model.state.photoStatus == .loaded)
        let saved = try #require(try storedEvents().first { $0.id != UUID(-21) })
        #expect(saved.photoLocalIdentifier == "photo-b")
        #expect(saved.photoCloudIdentifier == "cloud-b")
    }

    @Test
    func aBrushUsesAnAlbumEntryWhenTheAlbumColumnIsEmpty() async throws {
        let (manager, profile) = addEmma(album: nil)
        try insertSelections([ProfileAlbumSelection(id: UUID(-11), profileID: emmaID, localIdentifier: "album-here")])
        let photos = FakePhotoService(imageData: Data([1]), photosByAlbum: ["album-here": ["photo-a"]])
        let model = BrushingActivityViewModel(
            profileManager: manager,
            profile: profile,
            photoService: photos,
            dismiss: {},
            brushingDuration: 5
        )

        await model.loadPhoto()

        #expect(model.state.photoStatus == .loaded)
    }

    @Test
    func aBrushWithNoAlbumOnThisDeviceLoadsNoPhoto() async throws {
        let (manager, profile) = addEmma(album: "album-on-other-iphone")
        let photos = FakePhotoService(
            photoIdentifier: "photo",
            imageData: Data([1]),
            albumAvailabilities: ["album-on-other-iphone": .notFound]
        )
        let model = BrushingActivityViewModel(
            profileManager: manager,
            profile: profile,
            photoService: photos,
            dismiss: {},
            brushingDuration: 5
        )

        await model.loadPhoto()

        #expect(model.state.photoStatus == .unavailable)
    }
}
