//
//  BrushingActivityPhotoStatusTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Dependencies
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct BrushingActivityPhotoStatusTests {

    private func makeModel(
        albumIdentifier: String?,
        photoService: FakePhotoService = FakePhotoService()
    ) -> BrushingActivityViewModel {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday, selectedAlbumIdentifier: albumIdentifier)
        manager.addProfile(profile)
        return BrushingActivityViewModel(
            profileManager: manager,
            profile: profile,
            photoService: photoService,
            dismiss: {},
            brushingDuration: 5
        )
    }

    @Test func profileWithoutAlbumHasNoPhoto() async {
        let model = makeModel(albumIdentifier: nil)
        #expect(model.state.photoStatus == .unavailable)
        await model.loadPhoto()
        #expect(model.state.photoStatus == .unavailable)
        #expect(model.backgroundImageData == nil)
    }

    @Test func profileWithAlbumIsLoadingBeforeTheLoad() {
        let model = makeModel(albumIdentifier: "album")
        #expect(model.state.photoStatus == .loading)
    }

    @Test func emptyAlbumHasNoPhoto() async {
        let model = makeModel(albumIdentifier: "album", photoService: FakePhotoService())
        await model.loadPhoto()
        #expect(model.state.photoStatus == .unavailable)
    }

    @Test func failedImageLoadHasNoPhoto() async {
        let model = makeModel(
            albumIdentifier: "album",
            photoService: FakePhotoService(photoIdentifier: "photo", imageData: nil)
        )
        await model.loadPhoto()
        #expect(model.state.photoStatus == .unavailable)
        #expect(model.backgroundImageData == nil)
    }

    @Test func loadedImageHasPhoto() async {
        let data = Data([1, 2, 3])
        let model = makeModel(
            albumIdentifier: "album",
            photoService: FakePhotoService(photoIdentifier: "photo", imageData: data)
        )
        await model.loadPhoto()
        #expect(model.state.photoStatus == .loaded)
        #expect(model.backgroundImageData == data)
    }
}
