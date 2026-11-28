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

    /// Records each filter that the demo applies, and returns its title as the image data.
    @MainActor
    private final class RenderLog {
        var filters: [PhotoFilter] = []
    }

    private func makeDemo(
        albumIdentifier: String? = "album",
        photos: [String] = (1...20).map { "photo-\($0)" },
        log: RenderLog = RenderLog()
    ) -> FilterDemoViewModel {
        var photoService = FakePhotoService(imageData: Data("photo".utf8))
        photoService.albumPhotoIdentifiers = photos
        return FilterDemoViewModel(
            profileName: "Emma",
            albumIdentifier: albumIdentifier,
            photoService: photoService,
            render: { _, filter in
                await MainActor.run { log.filters.append(filter) }
                return Data(filter.title.utf8)
            }
        )
    }

    @Test func choicesAreOriginalThenEachFilter() {
        let titles = FilterDemoViewModel.choices.map(\.title)
        #expect(titles.first == "Original")
        #expect(titles.count == PhotoFilter.allCases.count + 1)
        #expect(titles.contains("Pixel Art"))
    }

    @Test func demoSamplesTwelveDifferentPhotosAndFiltersThem() async {
        let log = RenderLog()
        let viewModel = makeDemo(log: log)

        await viewModel.viewAppeared()

        #expect(viewModel.state.samples.count == 12)
        #expect(Set(viewModel.state.samples.map(\.id)).count == 12)
        #expect(viewModel.state.selection.filter == .cartoon)
        #expect(log.filters == Array(repeating: .cartoon, count: 12))
        #expect(viewModel.state.samples.first?.image(for: viewModel.state.selection) == Data("Cartoon".utf8))
        #expect(viewModel.state.isLoading == false)
    }

    @Test func smallAlbumGivesEachPhoto() async {
        let viewModel = makeDemo(photos: ["a", "b", "c"])

        await viewModel.viewAppeared()

        #expect(Set(viewModel.state.samples.map(\.id)) == ["a", "b", "c"])
    }

    @Test func eachFilterIsAppliedOneTime() async {
        let log = RenderLog()
        let viewModel = makeDemo(photos: ["a", "b"], log: log)
        await viewModel.viewAppeared()

        await viewModel.choiceSelected(FilterDemoViewModel.Choice(filter: .pixelArt))
        await viewModel.choiceSelected(FilterDemoViewModel.Choice(filter: .cartoon))
        await viewModel.choiceSelected(FilterDemoViewModel.Choice(filter: .pixelArt))

        #expect(log.filters == [.cartoon, .cartoon, .pixelArt, .pixelArt])
    }

    @Test func originalShowsThePhotoAndFiltersNothing() async {
        let log = RenderLog()
        let viewModel = makeDemo(photos: ["a"], log: log)
        await viewModel.viewAppeared()

        await viewModel.choiceSelected(FilterDemoViewModel.Choice(filter: nil))

        #expect(viewModel.state.samples.first?.image(for: viewModel.state.selection) == Data("photo".utf8))
        #expect(log.filters == [.cartoon])
    }

    @Test func newPhotosSamplesAgain() async {
        let log = RenderLog()
        let viewModel = makeDemo(log: log)
        await viewModel.viewAppeared()
        let firstSamples = viewModel.state.samples.map(\.id)

        await viewModel.reshuffleButtonTapped()

        #expect(viewModel.state.samples.map(\.id) != firstSamples)
        #expect(log.filters.count == 24)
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
