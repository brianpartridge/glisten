//
//  GeneratedImageDebugScreens.swift
//  Glisten
//
//  The view models of two debug menu screens for generated images. Compiled only when
//  DEBUG_MENU is set.
//

#if DEBUG_MENU
import Dependencies
import Foundation

// MARK: - Cached images

/// The Cached Images screen of the debug menu: the images in the cache of one profile.
@MainActor @Observable
public final class CachedImagesViewModel {
    public struct ViewState: Equatable, Sendable {
        public var profileName: String
        /// Nil until the first load. Oldest first, which is the order that brushes use.
        public var images: [PreparedImage]?

        public init(profileName: String) {
            self.profileName = profileName
        }
    }

    public var state: ViewState
    private let profileID: UUID
    @ObservationIgnored @Dependency(\.preparedImageStore) private var store

    public init(profileID: UUID, profileName: String) {
        self.profileID = profileID
        state = ViewState(profileName: profileName)
    }

    public func viewAppeared() async {
        await reload()
    }

    public func deleteButtonTapped(imageID: UUID) async {
        let store = store
        let profileID = profileID
        await Task.detached { store.remove(imageID, profileID) }.value
        await reload()
    }

    private func reload() async {
        let store = store
        let profileID = profileID
        state.images = await Task.detached { store.load(profileID) }.value
    }
}

// MARK: - Filter demo

/// The Filter Demo screen of the debug menu: a grid of photos sampled from the album of a
/// profile, with one `PhotoFilter` applied. Each filter is applied one time and kept, so a
/// change back to a filter is instant.
@MainActor @Observable
public final class FilterDemoViewModel {
    /// A choice of the filter buttons. A `nil` filter is the original photo.
    public struct Choice: Hashable, Sendable, Identifiable {
        public let filter: PhotoFilter?
        public var id: String { filter?.rawValue ?? "original" }
        public var title: String { filter?.title ?? "Original" }

        public init(filter: PhotoFilter?) {
            self.filter = filter
        }
    }

    public struct Sample: Equatable, Sendable, Identifiable {
        public let id: String
        public var original: Data
        /// The filtered image of each filter that is done.
        public var filtered: [PhotoFilter: Data] = [:]

        public func image(for choice: Choice) -> Data? {
            guard let filter = choice.filter else { return original }
            return filtered[filter]
        }
    }

    public struct ViewState: Equatable, Sendable {
        public var profileName: String
        public var selection = Choice(filter: .cartoon)
        public var samples: [Sample] = []
        public var isLoading = false
        public var message: String?

        public init(profileName: String) {
            self.profileName = profileName
        }
    }

    /// Original, then each filter of the catalog.
    public static let choices: [Choice] = [Choice(filter: nil)] + PhotoFilter.allCases.map(Choice.init)
    /// The number of photos in the grid.
    public static let sampleCount = 12
    /// The size for which each photo loads. The photo keeps its aspect ratio.
    public static let sampleSize = 400.0

    public var state: ViewState
    private let albumIdentifier: String?
    private let photoService: any PhotoService
    private let render: @Sendable (Data, PhotoFilter) async throws -> Data
    @ObservationIgnored @Dependency(\.withRandomNumberGenerator) private var withRandomNumberGenerator

    public init(
        profileName: String,
        albumIdentifier: String?,
        photoService: any PhotoService,
        render: @escaping @Sendable (Data, PhotoFilter) async throws -> Data = { data, filter in
            try await Task.detached(priority: .userInitiated) { try filter.render(data) }.value
        }
    ) {
        self.albumIdentifier = albumIdentifier
        self.photoService = photoService
        self.render = render
        state = ViewState(profileName: profileName)
    }

    /// Samples the photos, then filters them with the selected style.
    public func viewAppeared() async {
        guard state.samples.isEmpty else { return }
        await loadSamples()
        await filterSelection()
    }

    public func choiceSelected(_ choice: Choice) async {
        state.selection = choice
        await filterSelection()
    }

    /// Samples new photos from the album.
    public func reshuffleButtonTapped() async {
        await loadSamples()
        await filterSelection()
    }

    private func loadSamples() async {
        guard let albumIdentifier else {
            state.message = "The profile has no album."
            return
        }
        state.isLoading = true
        defer { state.isLoading = false }
        _ = await photoService.requestAuthorization()
        let all = photoService.photoIdentifiers(inAlbum: albumIdentifier)
        let count = Self.sampleCount
        let identifiers = withRandomNumberGenerator { Self.sample(all, count: count, using: &$0) }
        var samples: [Sample] = []
        for identifier in identifiers {
            if let data = await photoService.loadImageData(
                for: identifier, targetWidth: Self.sampleSize, targetHeight: Self.sampleSize
            ) {
                samples.append(Sample(id: identifier, original: data))
            }
        }
        state.samples = samples
        state.message = samples.isEmpty ? "The album has no photos." : nil
    }

    /// Filters each sample that has no image for the selected filter yet.
    private func filterSelection() async {
        guard let filter = state.selection.filter else { return }
        state.isLoading = true
        defer { state.isLoading = false }
        for index in state.samples.indices where state.samples[index].filtered[filter] == nil {
            let sample = state.samples[index]
            let filtered = try? await render(sample.original, filter)
            // The samples can change during the await. Check the sample before the write.
            guard index < state.samples.count, state.samples[index].id == sample.id else { return }
            state.samples[index].filtered[filter] = filtered
            // A new selection during the await starts its own pass.
            guard state.selection.filter == filter else { return }
        }
    }

    /// Up to `count` different items, picked at random.
    nonisolated static func sample(
        _ items: [String],
        count: Int,
        using generator: inout some RandomNumberGenerator
    ) -> [String] {
        var pool = items
        var picked: [String] = []
        while picked.count < count, !pool.isEmpty {
            let index = Int(generator.next() % UInt64(pool.count))
            picked.append(pool.remove(at: index))
        }
        return picked
    }
}
#endif
