//
//  StableDiffusionTuningViewModel.swift
//  Glisten
//
//  The SD Tuning screen of the debug menu. Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import Dependencies
import Foundation

/// Generates images from one photo of the profile's album with settings that you change, so
/// you can compare them. Save stores the settings for the style, and brushes then use them.
@MainActor @Observable
public final class StableDiffusionTuningViewModel {
    public struct ViewState: Equatable, Sendable {
        public var profileName: String
        /// The model that generations use. The debug menu selects it.
        public var modelTitle = StableDiffusionModelSelection().value.title
        public var style: GeneratedImageStyle = .animation
        public var settings = StableDiffusionSettings.defaults(for: .animation)
        /// The settings that brushes use for the style now.
        public var savedSettings = StableDiffusionSettings.defaults(for: .animation)
        public var seedPhoto: Data?
        public var result: Data?
        /// The seed of the last result.
        public var lastSeed: UInt32?
        /// The prompt that the model got for the last result, with the photo description.
        public var lastPrompt: String?
        public var detail: String?
        public var message: String?
        public var isLoadingPhoto = false
        public var isGenerating = false

        public init(profileName: String) {
            self.profileName = profileName
        }

        public var styleOptions: [GeneratedImageStyle] { GeneratedImageStyle.drawableStyles }
        public var isSaved: Bool { settings == savedSettings }
        public var isDefault: Bool { settings == .defaults(for: style) }
        public var canGenerate: Bool { seedPhoto != nil && !isGenerating && !settings.prompt.isEmpty }
    }

    /// The size for which the seed photo loads.
    static let photoSize = 800.0

    public var state: ViewState
    private let albumIdentifier: String?
    private let photoService: any PhotoService
    private let generate: @MainActor (Data, StableDiffusionSettings) async throws -> StableDiffusionGenerator.Output
    @ObservationIgnored private var generation: Task<Void, Never>?
    @ObservationIgnored private let settingsOverride = StableDiffusionSettingsOverride()
    @ObservationIgnored @Dependency(\.withRandomNumberGenerator) private var withRandomNumberGenerator

    public init(
        profileName: String,
        albumIdentifier: String?,
        photoService: any PhotoService,
        generate: @escaping @MainActor (Data, StableDiffusionSettings) async throws
            -> StableDiffusionGenerator.Output = { seed, settings in
            try await StableDiffusionGenerator().generate(from: seed, settings: settings)
        }
    ) {
        self.albumIdentifier = albumIdentifier
        self.photoService = photoService
        self.generate = generate
        state = ViewState(profileName: profileName)
        loadSettings()
    }

    // MARK: - Actions

    public func viewAppeared() async {
        guard state.seedPhoto == nil else { return }
        await loadPhoto()
    }

    public func viewDisappeared() {
        generation?.cancel()
    }

    public func newPhotoButtonTapped() async {
        await loadPhoto()
    }

    public func styleSelected(_ style: GeneratedImageStyle) {
        state.style = style
        loadSettings()
    }

    /// A fixed seed gives the same result for the same settings, so only your change shows.
    /// On, it uses the seed of the last result, or a new random seed.
    public func fixedSeedToggled(_ isOn: Bool) {
        if isOn {
            state.settings.seed = state.lastSeed
                ?? withRandomNumberGenerator { UInt32.random(in: 0...UInt32.max, using: &$0) }
        } else {
            state.settings.seed = nil
        }
    }

    public func generateButtonTapped() {
        guard state.canGenerate, let seedPhoto = state.seedPhoto else { return }
        state.isGenerating = true
        state.message = nil
        state.result = nil
        let settings = state.settings
        generation = Task {
            defer {
                state.isGenerating = false
                generation = nil
            }
            do {
                let output = try await generate(seedPhoto, settings)
                state.result = output.imageData
                state.lastSeed = output.seed
                state.lastPrompt = output.prompt
                state.detail = output.detail
            } catch is CancellationError {
                return
            } catch {
                state.message = ImageGeneration.describe(error)
            }
        }
    }

    public func cancelButtonTapped() {
        generation?.cancel()
    }

    /// Brushes of all profiles use these settings for the style.
    public func saveButtonTapped() {
        settingsOverride.setValue(state.settings, for: state.style)
        state.savedSettings = state.settings
    }

    /// Removes the saved settings of the style. Brushes use the defaults again.
    public func resetButtonTapped() {
        settingsOverride.setValue(nil, for: state.style)
        loadSettings()
    }

    // MARK: - Helpers

    private func loadSettings() {
        state.savedSettings = settingsOverride.settings(for: state.style)
        state.settings = state.savedSettings
    }

    private func loadPhoto() async {
        guard let albumIdentifier else {
            state.message = "The profile has no album."
            return
        }
        state.isLoadingPhoto = true
        defer { state.isLoadingPhoto = false }
        _ = await photoService.requestAuthorization()
        let identifiers = photoService.photoIdentifiers(inAlbum: albumIdentifier)
        guard let identifier = withRandomNumberGenerator({
            FilterDemoViewModel.sample(identifiers, count: 1, using: &$0).first
        }) else {
            state.message = "The album has no photos."
            return
        }
        state.seedPhoto = await photoService.loadImageData(
            for: identifier, targetWidth: Self.photoSize, targetHeight: Self.photoSize
        )
        state.result = nil
        state.detail = nil
        state.lastPrompt = nil
        state.message = state.seedPhoto == nil ? "The photo did not load." : nil
    }
}
#endif
