//
//  GeneratedImageDebugViewModel.swift
//  Glisten
//

import Foundation

/// The generated images part of the Debug section on the profile edit screen. Only DEBUG_MENU
/// builds make one, in `ProfileDetailViewModel`.
///
/// It shows the cached image count, the step of a running preparation, and the log of the
/// profile. It can start a preparation now, clear the cache, and clear the log.
@MainActor @Observable
public final class GeneratedImageDebugViewModel {
    public struct ViewState: Equatable, Sendable {
        /// Nil until the first count.
        public var cachedImageCount: Int?
        public var message: String?

        public init() {}
    }

    public var state = ViewState()

    private let profileID: UUID
    private let profileManager: ProfileManager
    private let preparer: GeneratedImagePreparer
    private let photoService: any PhotoService
    private let makeImageGenerator: @MainActor () -> any ImageGenerator

    public init(
        profileID: UUID,
        profileManager: ProfileManager,
        preparer: GeneratedImagePreparer,
        photoService: any PhotoService,
        makeImageGenerator: @escaping @MainActor () -> any ImageGenerator
    ) {
        self.profileID = profileID
        self.profileManager = profileManager
        self.preparer = preparer
        self.photoService = photoService
        self.makeImageGenerator = makeImageGenerator
    }

    /// The most images in the cache for one profile.
    public var maximumCachedImages: Int { GeneratedImagePreparer.maximumCachedImages }

    /// The running preparation of the profile, or nil.
    public var progress: PreparationProgress? {
        preparer.progress[profileID]
    }

    /// The log entries of the profile, newest first.
    public var logEntries: [GenerationLogEntry] {
        preparer.log.filter { $0.profileID == profileID }.reversed()
    }

    // MARK: - Actions

    public func viewAppeared() async {
        await refreshCount()
    }

    /// Starts a preparation with the stored profile, then waits for it.
    public func generateNowButtonTapped() async {
        guard let profile = profileManager.getProfile(by: profileID) else { return }
        guard profile.usesGeneratedImages, profile.selectedAlbumIdentifier != nil else {
            state.message = "Turn on Generated Images, select an album, and save the profile first."
            return
        }
        state.message = nil
        let task = preparer.prepareImage(
            for: profile,
            events: profileManager.events(for: profileID),
            photoService: photoService,
            imageGenerator: makeImageGenerator()
        )
        let image = await task?.value
        await refreshCount()
        state.message = image == nil ? "No image. See the log." : "Made one image."
    }

    public func clearCacheButtonTapped() async {
        let count = await preparer.cachedImageCount(for: profileID)
        await preparer.removeAllImages(for: profileID)
        state.message = count == 1 ? "Removed 1 cached image." : "Removed \(count) cached images."
        await refreshCount()
    }

    public func clearLogButtonTapped() {
        preparer.clearLog(for: profileID)
    }

    private func refreshCount() async {
        state.cachedImageCount = await preparer.cachedImageCount(for: profileID)
    }
}
