//
//  PictureMakerViewModelTests.swift
//  GlistenTests
//

import Clocks
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

@Suite(.dependencies {
    $0.calendar = testCalendar
    $0.date.now = testNow
    $0.continuousClock = ImmediateClock()
    $0.preparedImageStore = .inMemory()
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))
    try $0.bootstrapDatabase()
})
@MainActor
struct PictureMakerViewModelTests {
    @Dependency(\.preparedImageStore) private var store

    private let profile = Profile(
        name: "Emma", birthday: testBirthday, selectedAlbumIdentifier: "album",
        usesGeneratedImages: true, generatedImageStyle: .sketch
    )

    private func makeViewModel(
        profile: Profile? = nil,
        photoIdentifier: String? = "photo"
    ) -> (PictureMakerViewModel, GeneratedImagePreparer) {
        let manager = ProfileManager()
        manager.addProfile(profile ?? self.profile)
        let preparer = GeneratedImagePreparer()
        let viewModel = PictureMakerViewModel(
            profileID: (profile ?? self.profile).id,
            profileManager: manager,
            preparer: preparer,
            photoService: FakePhotoService(photoIdentifier: photoIdentifier, imageData: Data("photo".utf8))
        )
        return (viewModel, preparer)
    }

    @Test func viewAppearedCountsTheCache() async {
        let (viewModel, _) = makeViewModel()
        #expect(viewModel.canMakePicture == false)

        await viewModel.viewAppeared()

        #expect(viewModel.state.cachedImageCount == 0)
        #expect(viewModel.canMakePicture)
    }

    @Test func makePictureShowsTheSheetWithASeed() async {
        let (viewModel, _) = makeViewModel()
        await viewModel.viewAppeared()

        await viewModel.makePictureButtonTapped()

        #expect(viewModel.state.isShowingPlayground)
        #expect(viewModel.state.seedImageData == Data("photo".utf8))
        #expect(viewModel.canMakePicture == false)
    }

    @Test func createdPictureGoesToTheCache() async throws {
        let (viewModel, preparer) = makeViewModel()
        await viewModel.makePictureButtonTapped()

        await viewModel.pictureCreated(imageData: Data("picture".utf8))

        let image = try #require(store.load(profile.id).first)
        #expect(image.imageData == Data("picture".utf8))
        #expect(image.seedPhotoIdentifier == "photo")
        #expect(image.style == .sketch)
        #expect(viewModel.state.isShowingPlayground == false)
        #expect(viewModel.state.seedImageData == nil)
        #expect(viewModel.state.cachedImageCount == 1)
        #expect(viewModel.state.message == "The next brush can show this picture.")
        #expect(preparer.log.last?.detail.hasPrefix("Made in Image Playground") == true)
        #expect(await preparer.takeImage(for: profile) == image)
    }

    @Test func fullCacheAddsNoPicture() async {
        let (viewModel, _) = makeViewModel()
        for _ in 0..<3 {
            store.save(PreparedImage(imageData: Data(), seedPhotoIdentifier: "seed", style: .sketch), profile.id)
        }
        await viewModel.viewAppeared()
        #expect(viewModel.canMakePicture == false)

        await viewModel.makePictureButtonTapped()
        await viewModel.pictureCreated(imageData: Data("picture".utf8))

        #expect(store.load(profile.id).count == 3)
        #expect(viewModel.state.message == "The cache is full.")
    }

    @Test func cancelAddsNothing() async {
        let (viewModel, _) = makeViewModel()
        await viewModel.makePictureButtonTapped()

        viewModel.playgroundCancelled()

        #expect(viewModel.state.isShowingPlayground == false)
        #expect(viewModel.state.seedImageData == nil)
        #expect(store.load(profile.id).isEmpty)
    }

    @Test func pictureThatDidNotLoadAddsNothing() async {
        let (viewModel, _) = makeViewModel()
        await viewModel.makePictureButtonTapped()

        await viewModel.pictureCreated(imageData: nil)

        #expect(store.load(profile.id).isEmpty)
        #expect(viewModel.state.message == "The picture did not load.")
    }

    @Test func emptyAlbumShowsNoSheet() async {
        let (viewModel, _) = makeViewModel(photoIdentifier: nil)

        await viewModel.makePictureButtonTapped()

        #expect(viewModel.state.isShowingPlayground == false)
        #expect(viewModel.state.message == "The album has no photo to start from.")
    }

    @Test func settingOffShowsNoSheet() async {
        var profile = profile
        profile.usesGeneratedImages = false
        let (viewModel, _) = makeViewModel(profile: profile)

        await viewModel.makePictureButtonTapped()

        #expect(viewModel.state.isShowingPlayground == false)
        #expect(viewModel.state.message == "Turn on Generated Images, select an album, and save the profile first.")
    }
}
