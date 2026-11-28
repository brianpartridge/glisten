//
//  GeneratedImageDebugScreensTests.swift
//  GlistenTests
//

#if DEBUG_MENU
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

@Suite(.dependencies {
    $0.preparedImageStore = .inMemory()
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))
})
@MainActor
struct GeneratedImageDebugScreensTests {
    @Dependency(\.preparedImageStore) private var store
    private let profileID = UUID()

    // MARK: - Cached images

    @Test func cachedImagesLoadOldestFirst() async {
        let first = PreparedImage(imageData: Data("a".utf8), seedPhotoIdentifier: "seed-a", style: .animation)
        let second = PreparedImage(imageData: Data("b".utf8), seedPhotoIdentifier: "seed-b", style: .sketch)
        store.save(first, profileID)
        store.save(second, profileID)
        let viewModel = CachedImagesViewModel(profileID: profileID, profileName: "Emma")
        #expect(viewModel.state.images == nil)

        await viewModel.viewAppeared()

        #expect(viewModel.state.images == [first, second])
    }

    @Test func deleteRemovesOneImage() async {
        let first = PreparedImage(imageData: Data("a".utf8), seedPhotoIdentifier: "seed-a", style: .animation)
        let second = PreparedImage(imageData: Data("b".utf8), seedPhotoIdentifier: "seed-b", style: .animation)
        store.save(first, profileID)
        store.save(second, profileID)
        let viewModel = CachedImagesViewModel(profileID: profileID, profileName: "Emma")

        await viewModel.deleteButtonTapped(imageID: first.id)

        #expect(viewModel.state.images == [second])
        #expect(store.load(profileID) == [second])
    }

    // MARK: - Filter demo

    private func makeDemo(
        albumIdentifier: String? = "album",
        photos: [String] = (1...20).map { "photo-\($0)" },
        generator: FakeImageGenerator = FakeImageGenerator(result: .success(Data("filtered".utf8)))
    ) -> FilterDemoViewModel {
        var photoService = FakePhotoService(imageData: Data("photo".utf8))
        photoService.albumPhotoIdentifiers = photos
        return FilterDemoViewModel(
            profileName: "Emma",
            albumIdentifier: albumIdentifier,
            photoService: photoService,
            imageGenerator: generator
        )
    }

    @Test func choicesAreOriginalThenEachStyle() {
        #expect(FilterDemoViewModel.choices.map(\.title) == ["Original", "Cartoon", "Comic", "Sketch"])
    }

    @Test func demoSamplesTwelveDifferentPhotosAndFiltersThem() async {
        let generator = FakeImageGenerator(result: .success(Data("filtered".utf8)))
        let viewModel = makeDemo(generator: generator)

        await viewModel.viewAppeared()

        #expect(viewModel.state.samples.count == 12)
        #expect(Set(viewModel.state.samples.map(\.id)).count == 12)
        #expect(viewModel.state.selection.style == .animation)
        #expect(generator.styles == Array(repeating: .animation, count: 12))
        let first = viewModel.state.samples.first
        #expect(first?.image(for: viewModel.state.selection) == Data("filtered".utf8))
        #expect(viewModel.state.isLoading == false)
    }

    @Test func smallAlbumGivesEachPhoto() async {
        let viewModel = makeDemo(photos: ["a", "b", "c"])

        await viewModel.viewAppeared()

        #expect(Set(viewModel.state.samples.map(\.id)) == ["a", "b", "c"])
    }

    @Test func eachStyleIsFilteredOneTime() async {
        let generator = FakeImageGenerator(result: .success(Data("filtered".utf8)))
        let viewModel = makeDemo(photos: ["a", "b"], generator: generator)
        await viewModel.viewAppeared()

        await viewModel.choiceSelected(FilterDemoViewModel.Choice(style: .sketch))
        await viewModel.choiceSelected(FilterDemoViewModel.Choice(style: .animation))
        await viewModel.choiceSelected(FilterDemoViewModel.Choice(style: .sketch))

        #expect(generator.styles == [.animation, .animation, .sketch, .sketch])
    }

    @Test func originalShowsThePhotoAndFiltersNothing() async {
        let generator = FakeImageGenerator(result: .success(Data("filtered".utf8)))
        let viewModel = makeDemo(photos: ["a"], generator: generator)
        await viewModel.viewAppeared()

        await viewModel.choiceSelected(FilterDemoViewModel.Choice(style: nil))

        #expect(viewModel.state.samples.first?.image(for: viewModel.state.selection) == Data("photo".utf8))
        #expect(generator.styles == [.animation])
    }

    @Test func newPhotosSamplesAgain() async {
        let generator = FakeImageGenerator(result: .success(Data("filtered".utf8)))
        let viewModel = makeDemo(generator: generator)
        await viewModel.viewAppeared()
        let firstSamples = viewModel.state.samples.map(\.id)

        await viewModel.reshuffleButtonTapped()

        #expect(viewModel.state.samples.map(\.id) != firstSamples)
        #expect(generator.styles.count == 24)
    }

    @Test func profileWithoutAlbumShowsAMessage() async {
        let viewModel = makeDemo(albumIdentifier: nil)

        await viewModel.viewAppeared()

        #expect(viewModel.state.samples.isEmpty)
        #expect(viewModel.state.message == "The profile has no album.")
    }

    @Test func sampleNeverRepeatsAnItem() {
        var generator = SeededRandomNumberGenerator(seed: 3)
        let picked = FilterDemoViewModel.sample(["a", "b", "c", "d"], count: 3, using: &generator)
        #expect(picked.count == 3)
        #expect(Set(picked).count == 3)
    }
}
#endif
