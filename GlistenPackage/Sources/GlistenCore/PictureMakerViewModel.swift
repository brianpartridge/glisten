//
//  PictureMakerViewModel.swift
//  Glisten
//

import Foundation

/// The Make a Picture row on the profile edit screen. iOS 27 has no background image
/// generation, so a parent makes pictures in Apple's Image Playground sheet. The row picks a
/// random seed photo, the view shows the sheet with it, and the picture goes to the cache of
/// the profile. Later brushes reveal the cached pictures.
///
/// It uses the saved profile, so a change on the form counts only after a save.
@MainActor @Observable
public final class PictureMakerViewModel {
    public struct ViewState: Equatable, Sendable {
        /// Nil until the first count.
        public var cachedImageCount: Int?
        public var isLoadingSeed = false
        /// The view shows the Image Playground sheet while this is true.
        public var isShowingPlayground = false
        /// The seed photo that the sheet starts from.
        public var seedImageData: Data?
        public var message: String?

        public init() {}
    }

    public var state = ViewState()

    private let profileID: UUID
    private let profileManager: ProfileManager
    private let preparer: GeneratedImagePreparer
    private let photoService: any PhotoService
    private var seedPhotoIdentifier: String?

    public init(
        profileID: UUID,
        profileManager: ProfileManager,
        preparer: GeneratedImagePreparer,
        photoService: any PhotoService
    ) {
        self.profileID = profileID
        self.profileManager = profileManager
        self.preparer = preparer
        self.photoService = photoService
    }

    public var maximumCachedImages: Int { GeneratedImagePreparer.maximumCachedImages }

    /// True when the cache has space and no seed photo loads now.
    public var canMakePicture: Bool {
        guard let count = state.cachedImageCount else { return false }
        return count < maximumCachedImages && !state.isLoadingSeed && !state.isShowingPlayground
    }

    // MARK: - Actions

    public func viewAppeared() async {
        await refreshCount()
    }

    /// Picks a random seed photo, then shows the Image Playground sheet.
    public func makePictureButtonTapped() async {
        guard let profile = profileManager.getProfile(by: profileID) else { return }
        guard profile.usesGeneratedImages, profile.selectedAlbumIdentifier != nil else {
            state.message = "Turn on Generated Images, select an album, and save the profile first."
            return
        }
        state.message = nil
        state.isLoadingSeed = true
        let seed = await preparer.seedPhoto(
            for: profile, events: profileManager.events(for: profileID), photoService: photoService
        )
        state.isLoadingSeed = false
        guard let seed else {
            state.message = "The album has no photo to start from."
            return
        }
        seedPhotoIdentifier = seed.identifier
        state.seedImageData = seed.data
        state.isShowingPlayground = true
    }

    /// The parent picked a picture in the sheet. `imageData` is nil when the file did not load.
    public func pictureCreated(imageData: Data?) async {
        state.isShowingPlayground = false
        defer {
            seedPhotoIdentifier = nil
            state.seedImageData = nil
        }
        guard let imageData, let seedPhotoIdentifier, let profile = profileManager.getProfile(by: profileID) else {
            state.message = "The picture did not load."
            return
        }
        let added = await preparer.addImage(imageData, seedPhotoIdentifier: seedPhotoIdentifier, for: profile)
        state.message = added ? "The next brush can show this picture." : "The cache is full."
        await refreshCount()
    }

    public func playgroundCancelled() {
        state.isShowingPlayground = false
        seedPhotoIdentifier = nil
        state.seedImageData = nil
    }

    private func refreshCount() async {
        state.cachedImageCount = await preparer.cachedImageCount(for: profileID)
    }
}
