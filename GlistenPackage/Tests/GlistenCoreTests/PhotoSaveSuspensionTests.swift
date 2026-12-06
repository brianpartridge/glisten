//
//  PhotoSaveSuspensionTests.swift
//  GlistenCoreTests
//
//  Issue #96, phase 3: the profile save waits for Photos to map the picked album. These tests
//  hold the mapping open, so they check what happens during the wait.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

/// A photo service that holds each local-to-cloud mapping until the test calls `open()`.
/// It sends a value on `entered` when a mapping starts to wait. Each other call goes to `base`.
@MainActor
final class GatedPhotoService: PhotoService {
    let base: FakePhotoService
    let entered: AsyncStream<Void>
    private let enteredContinuation: AsyncStream<Void>.Continuation
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(base: FakePhotoService) {
        self.base = base
        (entered, enteredContinuation) = AsyncStream<Void>.makeStream()
    }

    func open() {
        let continuations = waiting
        waiting = []
        continuations.forEach { $0.resume() }
    }

    func cloudIdentifiers(forLocalIdentifiers localIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
            enteredContinuation.yield()
        }
        return await base.cloudIdentifiers(forLocalIdentifiers: localIdentifiers)
    }

    func requestAuthorization() async -> Bool { await base.requestAuthorization() }
    func getAlbumTitle(for identifier: String) -> String? { base.getAlbumTitle(for: identifier) }
    func albumAvailability(for identifier: String) -> AlbumAvailability { base.albumAvailability(for: identifier) }
    func getRandomPhotoIdentifier(
        from albumIdentifier: String,
        viewedIdentifiers: [String],
        recentlyUsedIdentifiers: [String]
    ) -> String? {
        base.getRandomPhotoIdentifier(
            from: albumIdentifier,
            viewedIdentifiers: viewedIdentifiers,
            recentlyUsedIdentifiers: recentlyUsedIdentifiers
        )
    }
    func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? {
        await base.loadImageData(for: localIdentifier, targetWidth: targetWidth, targetHeight: targetHeight)
    }
    func loadThumbnailData(for localIdentifier: String) async -> Data? { await base.loadThumbnailData(for: localIdentifier) }
    func localIdentifiers(forCloudIdentifiers cloudIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        await base.localIdentifiers(forCloudIdentifiers: cloudIdentifiers)
    }
    func smartAlbumSubtype(forAlbum localIdentifier: String) -> Int? { base.smartAlbumSubtype(forAlbum: localIdentifier) }
    func smartAlbumLocalIdentifier(forSubtype subtype: Int) -> String? { base.smartAlbumLocalIdentifier(forSubtype: subtype) }
    func photoExists(localIdentifier: String) -> Bool { base.photoExists(localIdentifier: localIdentifier) }
}

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct PhotoSaveSuspensionTests {
    private let emmaID = UUID(-1)

    private func storedSelections() throws -> [ProfileAlbumSelection] {
        try currentDatabase.read { db in try ProfileAlbumSelection.fetchAll(db) }
    }

    private struct Edit {
        let manager: ProfileManager
        let profile: Profile
        let model: ProfileCreationViewModel
        let photos: GatedPhotoService
    }

    private func makeEdit() -> Edit {
        let manager = ProfileManager()
        let profile = Profile(id: emmaID, name: "Emma", birthday: testBirthday, selectedAlbumIdentifier: "album-old")
        manager.addProfile(profile)
        let photos = GatedPhotoService(base: FakePhotoService(cloudIdentifiersByLocalIdentifier: ["album-new": "cloud-new"]))
        let model = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: {},
            photoService: photos
        )
        return Edit(manager: manager, profile: profile, model: model, photos: photos)
    }

    @Test
    func aSecondSaveAndAFormChangeDuringTheMappingWriteNothing() async throws {
        let edit = makeEdit()
        let (manager, model, photos) = (edit.manager, edit.model, edit.photos)
        model.state.name = "Emma B"
        model.albumSelected(identifier: "album-new", title: "Beach")

        let save = Task { await model.saveButtonTapped() }
        try await nextValue(of: photos.entered)
        #expect(model.state.isSaving)

        await model.saveButtonTapped()
        model.state.name = "Changed during the save"
        model.albumSelected(identifier: "album-other", title: "Park")
        photos.open()
        await save.value

        #expect(!model.state.isSaving)
        let stored = try #require(manager.getProfile(by: emmaID))
        #expect(stored.name == "Emma B")
        #expect(stored.selectedAlbumIdentifier == "album-new")
        let selections = try storedSelections()
        #expect(selections.map(\.localIdentifier) == ["album-new"])
        #expect(selections.first?.cloudIdentifier == "cloud-new")
    }

    @Test
    func aProfileDeletedDuringTheMappingIsNotCreatedAndGetsNoAlbumEntry() async throws {
        let edit = makeEdit()
        let (manager, profile, model, photos) = (edit.manager, edit.profile, edit.model, edit.photos)
        model.albumSelected(identifier: "album-new", title: "Beach")

        let save = Task { await model.saveButtonTapped() }
        try await nextValue(of: photos.entered)
        manager.deleteProfile(profile)
        photos.open()
        await save.value

        #expect(manager.getProfile(by: emmaID) == nil)
        #expect(try storedSelections().isEmpty)
    }
}
