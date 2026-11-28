//
//  DebugMenuViewModel.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set. Package.swift sets it for Debug builds, and
//  ci_scripts/ci_pre_xcodebuild.sh sets it for a Release build when GLISTEN_DEBUG_MENU=YES.
//

#if DEBUG_MENU
import Dependencies
import Foundation

// MARK: - Brush duration override

/// The brush duration that the debug menu sets. It is kept across launches in `keyValueStore`.
///
/// Read and write it only in DEBUG_MENU builds. Other builds use
/// `BrushingActivityViewModel.defaultBrushingDuration`.
public struct BrushingDurationOverride: Sendable {
    /// The choices that the debug menu offers, in seconds. `nil` is the default duration.
    public static let options: [TimeInterval?] = [5, 10, 30, nil]

    static let key = "debug.brushingDurationSeconds"

    @Dependency(\.keyValueStore) private var keyValueStore

    public init() {}

    /// The stored duration, or `nil` when the debug menu set none.
    public var value: TimeInterval? {
        let seconds = keyValueStore.integer(forKey: Self.key)
        return seconds > 0 ? TimeInterval(seconds) : nil
    }

    /// Stores the duration. `nil` removes the override, so the brush uses the default duration.
    public func setValue(_ duration: TimeInterval?) {
        if let duration {
            keyValueStore.set(Int(duration.rounded()), forKey: Self.key)
        } else {
            keyValueStore.removeValue(forKey: Self.key)
        }
    }
}

// MARK: - Brush control style override

/// The brushing control style that the debug menu sets. It is kept across launches in `keyValueStore`.
///
/// Read and write it only in DEBUG_MENU builds. Other builds use `.legacy`.
public struct BrushingControlStyleOverride: Sendable {
    static let key = "debug.brushingControlStyle"
    /// The stored integer for `.floating`. `.legacy` is the default, so it removes the key.
    static let floatingValue = 1

    @Dependency(\.keyValueStore) private var keyValueStore

    public init() {}

    /// The stored style, or `.legacy` when the debug menu set none.
    public var value: BrushingControlStyle {
        keyValueStore.integer(forKey: Self.key) == Self.floatingValue ? .floating : .legacy
    }

    /// Stores the style. `.legacy` removes the stored value.
    public func setValue(_ style: BrushingControlStyle) {
        switch style {
        case .legacy:
            keyValueStore.removeValue(forKey: Self.key)
        case .floating:
            keyValueStore.set(Self.floatingValue, forKey: Self.key)
        }
    }
}

// MARK: - Image generator override

/// The image generator that the debug menu selects.
public enum ImageGeneratorMode: Int, CaseIterable, Sendable {
    /// The Core Image generator.
    case real = 0
    /// The Core Image generator after a 5 second delay, so you can watch the progress.
    case slow = 1
    /// A generation that always fails.
    case failure = 2
    /// A generation that never ends, so the brush times out.
    case timeout = 3
    /// Stable Diffusion on the device. It needs the model from the debug menu.
    case stableDiffusion = 4

    public var title: String {
        switch self {
        case .real: "Normal"
        case .slow: "Slow"
        case .failure: "Fail"
        case .timeout: "Hang"
        case .stableDiffusion: "SD"
        }
    }
}

/// The image generator mode that the debug menu sets. It is kept across launches in
/// `keyValueStore`. Other builds always use the real generator.
public struct ImageGeneratorOverride: Sendable {
    static let key = "debug.imageGeneratorMode"

    @Dependency(\.keyValueStore) private var keyValueStore

    public init() {}

    /// The stored mode, or `.real` when the debug menu set none.
    public var value: ImageGeneratorMode {
        ImageGeneratorMode(rawValue: keyValueStore.integer(forKey: Self.key)) ?? .real
    }

    /// Stores the mode. `.real` removes the stored value.
    public func setValue(_ mode: ImageGeneratorMode) {
        if mode == .real {
            keyValueStore.removeValue(forKey: Self.key)
        } else {
            keyValueStore.set(mode.rawValue, forKey: Self.key)
        }
    }
}

// MARK: - Calculations

public enum DebugMenuCalculations {
    /// The app version in the form "v1.0 (1)". A missing value shows as "?".
    public static func versionText(version: String?, build: String?) -> String {
        "v\(version ?? "?") (\(build ?? "?"))"
    }

    /// "5 seconds", "30 seconds", "1 minute", or "2 minutes".
    public static func durationText(_ duration: TimeInterval) -> String {
        let seconds = Int(duration.rounded())
        if seconds >= 60, seconds.isMultiple(of: 60) {
            let minutes = seconds / 60
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        }
        return seconds == 1 ? "1 second" : "\(seconds) seconds"
    }

    /// The short label of a duration choice: "5s", "2m", or "Default" for `nil`.
    public static func durationChoiceText(_ duration: TimeInterval?) -> String {
        guard let duration else { return "Default" }
        let seconds = Int(duration.rounded())
        if seconds >= 60, seconds.isMultiple(of: 60) {
            return "\(seconds / 60)m"
        }
        return "\(seconds)s"
    }
}

// MARK: - ViewModel

@MainActor @Observable
public final class DebugMenuViewModel {
    public struct ViewState: Equatable, Sendable {
        public enum ActiveSheet: Equatable, Sendable, Identifiable {
            case transfer

            public var id: Self { self }
        }

        public struct ProfileRow: Equatable, Sendable, Identifiable {
            public let id: UUID
            public let name: String
        }

        public var versionText: String = ""
        /// The stored override. `nil` means the brush uses `defaultBrushingDuration`.
        public var brushingDuration: TimeInterval?
        public var brushingDurationOptions: [TimeInterval?] = BrushingDurationOverride.options
        public var defaultBrushingDuration: TimeInterval = 0
        public var brushingControlStyle: BrushingControlStyle = .legacy
        public var brushingControlStyleOptions: [BrushingControlStyle] = BrushingControlStyle.allCases
        public var imageGeneratorMode: ImageGeneratorMode = .real
        public var imageGeneratorModeOptions: [ImageGeneratorMode] = ImageGeneratorMode.allCases
        public var stableDiffusionModel: StableDiffusionModel.Key = .stableDiffusion15
        public var profiles: [ProfileRow] = []
        public var statusMessage: String?
        public var activeSheet: ActiveSheet?

        public init() {}
    }

    public var state = ViewState()
    public var profileTransferViewModel: ProfileTransferViewModel?

    private let profileManager: ProfileManager
    private let navigationStore: NavigationStore
    private let notificationScheduler: any NotificationScheduler
    private let photoService: any PhotoService
    private let dismiss: () -> Void
    @ObservationIgnored private let brushingDurationOverride = BrushingDurationOverride()
    @ObservationIgnored private let brushingControlStyleOverride = BrushingControlStyleOverride()
    @ObservationIgnored private let imageGeneratorOverride = ImageGeneratorOverride()
    @ObservationIgnored private let stableDiffusionModelSelection = StableDiffusionModelSelection()
    @ObservationIgnored @Dependency(\.preparedImageStore) private var preparedImageStore

    public init(
        profileManager: ProfileManager,
        navigationStore: NavigationStore,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler(),
        photoService: any PhotoService = FakePhotoService(),
        appVersion: String?,
        buildNumber: String?,
        dismiss: @escaping () -> Void
    ) {
        self.profileManager = profileManager
        self.navigationStore = navigationStore
        self.notificationScheduler = notificationScheduler
        self.photoService = photoService
        self.dismiss = dismiss
        state.versionText = DebugMenuCalculations.versionText(version: appVersion, build: buildNumber)
        state.brushingDuration = brushingDurationOverride.value
        state.defaultBrushingDuration = BrushingActivityViewModel.defaultBrushingDuration
        state.brushingControlStyle = brushingControlStyleOverride.value
        state.imageGeneratorMode = imageGeneratorOverride.value
        state.stableDiffusionModel = stableDiffusionModelSelection.value.id
        refreshProfiles()
    }

    // MARK: - Actions

    public func brushingDurationSelected(_ duration: TimeInterval?) {
        brushingDurationOverride.setValue(duration)
        state.brushingDuration = duration
    }

    public func brushingControlStyleSelected(_ style: BrushingControlStyle) {
        brushingControlStyleOverride.setValue(style)
        state.brushingControlStyle = style
    }

    /// Stores the mode and removes all prepared images, so the next brush uses the new mode.
    public func imageGeneratorModeSelected(_ mode: ImageGeneratorMode) {
        imageGeneratorOverride.setValue(mode)
        state.imageGeneratorMode = mode
        for profile in profileManager.profiles {
            preparedImageStore.removeAll(profile.id)
        }
    }

    /// Stores the model for Stable Diffusion generations and removes all prepared images, so
    /// the next brush uses an image of the new model.
    public func stableDiffusionModelSelected(_ id: StableDiffusionModel.Key) {
        stableDiffusionModelSelection.setValue(id)
        state.stableDiffusionModel = id
        for profile in profileManager.profiles {
            preparedImageStore.removeAll(profile.id)
        }
    }

    /// The Cached Images screen for the profile.
    public func makeCachedImagesViewModel(profileID: UUID) -> CachedImagesViewModel {
        let name = profileManager.getProfile(by: profileID)?.name ?? ""
        return CachedImagesViewModel(profileID: profileID, profileName: name)
    }

    /// The Filter Demo screen for the album of the profile.
    public func makeFilterDemoViewModel(profileID: UUID) -> FilterDemoViewModel {
        let profile = profileManager.getProfile(by: profileID)
        return FilterDemoViewModel(
            profileName: profile?.name ?? "",
            albumIdentifier: profile?.selectedAlbumIdentifier,
            photoService: photoService
        )
    }

    /// The SD Tuning screen for the album of the profile.
    public func makeStableDiffusionTuningViewModel(profileID: UUID) -> StableDiffusionTuningViewModel {
        let profile = profileManager.getProfile(by: profileID)
        return StableDiffusionTuningViewModel(
            profileName: profile?.name ?? "",
            albumIdentifier: profile?.selectedAlbumIdentifier,
            photoService: photoService
        )
    }

    public func exportImportButtonTapped() {
        profileTransferViewModel = ProfileTransferViewModel(
            profileManager: profileManager,
            dismiss: { [weak self] in
                self?.transferSheetDismissed()
            }
        )
        state.activeSheet = .transfer
    }

    /// Copies the profile and its brushing events into a new profile named "<name> COPY".
    public func duplicateProfileButtonTapped(id: UUID) {
        guard let profile = profileManager.getProfile(by: id) else { return }
        let copy = Profile(
            name: "\(profile.name) COPY",
            birthday: profile.birthday,
            avatarImageData: profile.avatarImageData,
            selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
            imageRevealStyle: profile.imageRevealStyle,
            tintColor: profile.tintColor,
            brushingReminder: profile.brushingReminder,
            usesGeneratedImages: profile.usesGeneratedImages,
            generatedImageStyle: profile.generatedImageStyle
        )
        profileManager.addProfile(copy)
        for event in profileManager.events(for: profile.id) {
            profileManager.addEvent(BrushingEvent(
                profileID: copy.id,
                timestamp: event.timestamp,
                photoLocalIdentifier: event.photoLocalIdentifier,
                isStreakKeeper: event.isStreakKeeper,
                generatedPhotoLocalIdentifier: event.generatedPhotoLocalIdentifier
            ))
        }
        refreshProfiles()
        state.statusMessage = "Added \(copy.name)."
    }

    /// Asks for notification permission, then schedules a notification that fires after 3 seconds.
    public func testNotificationButtonTapped(id: UUID) async {
        guard let profile = profileManager.getProfile(by: id) else { return }
        let result = await notificationScheduler.scheduleTestNotification(
            profileId: profile.id,
            profileName: profile.name
        )
        switch result {
        case .scheduled:
            state.statusMessage = "A notification for \(profile.name) fires in 3 seconds."
        case .permissionDenied:
            state.statusMessage = "Notifications are not allowed. Turn them on in Settings."
        case .failed(let description):
            state.statusMessage = "The notification for \(profile.name) failed: \(description)"
        }
    }

    public func doneButtonTapped() {
        dismiss()
    }

    /// Runs when the transfer sheet closes, from Done or from a swipe down.
    /// An import can remove the profile that is open, so go back to the profile list.
    public func transferSheetDismissed() {
        state.activeSheet = nil
        profileTransferViewModel = nil
        refreshProfiles()
        if let selectedProfileId = navigationStore.selectedProfileId,
           profileManager.getProfile(by: selectedProfileId) == nil {
            navigationStore.clearNavigation()
        }
    }

    // MARK: - Private

    private func refreshProfiles() {
        state.profiles = profileManager.profiles.map { ViewState.ProfileRow(id: $0.id, name: $0.name) }
    }
}
#endif
