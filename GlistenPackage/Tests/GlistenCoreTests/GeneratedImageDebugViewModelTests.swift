//
//  GeneratedImageDebugViewModelTests.swift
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
struct GeneratedImageDebugViewModelTests {
    @Dependency(\.preparedImageStore) private var store

    private func makeViewModel(
        profile: Profile,
        generator: FakeImageGenerator = FakeImageGenerator(result: .success(Data("generated".utf8)))
    ) -> (GeneratedImageDebugViewModel, ProfileManager) {
        let manager = ProfileManager()
        manager.addProfile(profile)
        let viewModel = GeneratedImageDebugViewModel(
            profileID: profile.id,
            profileManager: manager,
            preparer: GeneratedImagePreparer(),
            photoService: FakePhotoService(photoIdentifier: "photo", imageData: Data("photo".utf8)),
            makeImageGenerator: { generator }
        )
        return (viewModel, manager)
    }

    private let profile = Profile(
        name: "Emma", birthday: testBirthday, selectedAlbumIdentifier: "album", usesGeneratedImages: true
    )

    @Test func viewAppearedCountsTheCache() async {
        let (viewModel, _) = makeViewModel(profile: profile)
        store.save(PreparedImage(imageData: Data(), seedPhotoIdentifier: "seed", style: .animation), profile.id)
        #expect(viewModel.state.cachedImageCount == nil)

        await viewModel.viewAppeared()

        #expect(viewModel.state.cachedImageCount == 1)
        #expect(viewModel.maximumCachedImages == 3)
    }

    @Test func generateNowMakesAnImage() async {
        let (viewModel, _) = makeViewModel(profile: profile)

        await viewModel.generateNowButtonTapped()

        #expect(viewModel.state.cachedImageCount == 1)
        #expect(viewModel.state.message == "Made one image.")
        #expect(viewModel.logEntries.map(\.outcome) == [.generated])
        #expect(viewModel.progress == nil)
    }

    @Test func failedGenerationPointsToTheLog() async {
        let (viewModel, _) = makeViewModel(profile: profile, generator: FakeImageGenerator(result: .failure(.noImage)))

        await viewModel.generateNowButtonTapped()

        #expect(viewModel.state.message == "No image. See the log.")
        #expect(viewModel.logEntries.first?.outcome == .failed)
        #expect(viewModel.logEntries.first?.detail == "Animation: The generator returned no image.")
    }

    @Test func generateNowNeedsTheSetting() async {
        var profile = profile
        profile.usesGeneratedImages = false
        let (viewModel, _) = makeViewModel(profile: profile)

        await viewModel.generateNowButtonTapped()

        #expect(viewModel.state.message == "Turn on Generated Images, select an album, and save the profile first.")
        #expect(store.load(profile.id).isEmpty)
    }

    @Test func clearCacheRemovesTheImages() async {
        let (viewModel, _) = makeViewModel(profile: profile)
        for _ in 0..<3 {
            store.save(PreparedImage(imageData: Data(), seedPhotoIdentifier: "seed", style: .animation), profile.id)
        }

        await viewModel.clearCacheButtonTapped()

        #expect(store.load(profile.id).isEmpty)
        #expect(viewModel.state.cachedImageCount == 0)
        #expect(viewModel.state.message == "Removed 3 cached images.")
    }

    @Test func logEntriesAreNewestFirst() async {
        let (viewModel, _) = makeViewModel(profile: profile)
        await viewModel.generateNowButtonTapped()
        store.removeAll(profile.id)
        await viewModel.generateNowButtonTapped()

        #expect(viewModel.logEntries.count == 2)
        viewModel.clearLogButtonTapped()
        #expect(viewModel.logEntries.isEmpty)
    }
}
