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
/// profile, with one style applied. Each style is filtered one time and kept, so a change
/// back to a style is instant.
@MainActor @Observable
public final class FilterDemoViewModel {
    /// A choice of the segmented control. `nil` style is the original photo.
    public struct Choice: Hashable, Sendable, Identifiable {
        public let style: GeneratedImageStyle?
        public var id: String { style?.rawValue ?? "Original" }
        public var title: String { style?.title ?? "Original" }
    }

    public struct Sample: Equatable, Sendable, Identifiable {
        public let id: String
        public var original: Data
        /// The filtered image of each style that is done.
        public var filtered: [GeneratedImageStyle: Data] = [:]

        public func image(for choice: Choice) -> Data? {
            guard let style = choice.style else { return original }
            return filtered[style]
        }
    }

    public struct ViewState: Equatable, Sendable {
        public var profileName: String
        public var selection = Choice(style: .animation)
        public var samples: [Sample] = []
        public var isLoading = false
        public var message: String?

        public init(profileName: String) {
            self.profileName = profileName
        }
    }

    /// Original, then each drawable style.
    public static let choices: [Choice] = [Choice(style: nil)] + GeneratedImageStyle.drawableStyles.map(Choice.init)
    /// The number of photos in the grid.
    public static let sampleCount = 12
    /// The size for which each photo loads. The photo keeps its aspect ratio.
    public static let sampleSize = 400.0

    public var state: ViewState
    private let albumIdentifier: String?
    private let photoService: any PhotoService
    private let imageGenerator: any ImageGenerator
    @ObservationIgnored @Dependency(\.withRandomNumberGenerator) private var withRandomNumberGenerator

    public init(
        profileName: String,
        albumIdentifier: String?,
        photoService: any PhotoService,
        imageGenerator: any ImageGenerator = CoreImageFilterGenerator()
    ) {
        self.albumIdentifier = albumIdentifier
        self.photoService = photoService
        self.imageGenerator = imageGenerator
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

    /// Filters each sample that has no image for the selected style yet.
    private func filterSelection() async {
        guard let style = state.selection.style else { return }
        state.isLoading = true
        defer { state.isLoading = false }
        for index in state.samples.indices where state.samples[index].filtered[style] == nil {
            let original = state.samples[index].original
            let filtered = try? await imageGenerator.generateImage(from: original, style: style)
            // The samples can change during the await. Check the sample before the write.
            guard index < state.samples.count, state.samples[index].original == original else { return }
            state.samples[index].filtered[style] = filtered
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
