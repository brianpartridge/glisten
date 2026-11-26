//
//  GeneratedImageFixture.swift
//  GlistenTests
//

import Clocks
import Dependencies
import Foundation
@testable import GlistenCore

/// A brushing screen for a profile with generated images, and the services around it.
@MainActor
final class GeneratedImageFixture {
    let photo = Data("photo".utf8)
    let generated = Data("generated".utf8)
    let thumbnail = Data("thumbnail".utf8)
    let manager: ProfileManager
    let profile: Profile
    let photoService: FakePhotoService
    let generator: FakeImageGenerator
    let preparer: GeneratedImagePreparer
    let store: PreparedImageStore
    let clock: TestClock<Duration>
    let preparesImagesDuringBrush: Bool
    /// The brushing screen.
    private(set) lazy var model = makeModel()

    init(
        usesGeneratedImages: Bool = true,
        style: GeneratedImageStyle = .animation,
        albumIdentifier: String? = "album",
        photoIdentifier: String? = "photo",
        savedPhotoIdentifier: String? = "saved-photo",
        generator: FakeImageGenerator = FakeImageGenerator(result: .success(Data("generated".utf8))),
        storedImages: [PreparedImage] = [],
        preparesImagesDuringBrush: Bool = true
    ) {
        let manager = ProfileManager()
        let profile = Profile(
            name: "Emma",
            birthday: testBirthday,
            selectedAlbumIdentifier: albumIdentifier,
            usesGeneratedImages: usesGeneratedImages,
            generatedImageStyle: style
        )
        manager.addProfile(profile)
        let store = PreparedImageStore.inMemory()
        for image in storedImages { store.save(image, profile.id) }
        let photoService = FakePhotoService(
            photoIdentifier: photoIdentifier,
            imageData: Data("photo".utf8),
            thumbnailData: Data("thumbnail".utf8),
            savedPhotoIdentifier: savedPhotoIdentifier
        )
        let clock = TestClock()
        let preparer = withDependencies {
            $0.continuousClock = clock
            $0.date.now = testNow
            $0.preparedImageStore = store
        } operation: {
            GeneratedImagePreparer()
        }
        self.manager = manager
        self.profile = profile
        self.photoService = photoService
        self.generator = generator
        self.preparer = preparer
        self.store = store
        self.clock = clock
        self.preparesImagesDuringBrush = preparesImagesDuringBrush
    }

    /// A cached image of the animation style, as a preparation makes it.
    static func cachedImage(_ name: String = "cached", style: GeneratedImageStyle = .animation) -> PreparedImage {
        PreparedImage(imageData: Data(name.utf8), seedPhotoIdentifier: "seed-\(name)", style: style)
    }

    /// A brushing screen for the profile. Each call makes a new screen with the same services.
    func makeModel() -> BrushingActivityViewModel {
        withDependencies {
            $0.continuousClock = clock
            $0.date.now = testNow
        } operation: {
            BrushingActivityViewModel(
                profileManager: manager,
                profile: profile,
                photoService: photoService,
                dismiss: {},
                brushingDuration: 5,
                imageGenerator: generator,
                imagePreparer: preparer,
                preparesImagesDuringBrush: preparesImagesDuringBrush
            )
        }
    }

    /// Runs the completion of the brush, as the timer does at the end.
    func completeBrush() {
        model.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)
    }
}
