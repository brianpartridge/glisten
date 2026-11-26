//
//  BrushingActivityImageGenerationTests.swift
//  GlistenTests
//

import Clocks
import ConcurrencyExtras
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

@Suite(.serialized, .dependencies {
    $0.calendar = testCalendar
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))
    try $0.bootstrapDatabase()
})
@MainActor
struct BrushingActivityImageGenerationTests {
    private typealias Fixture = GeneratedImageFixture

    // MARK: - Loading

    @Test func cachedImageIsRevealed() async {
        let cached = Fixture.cachedImage()
        let fixture = Fixture(storedImages: [cached])

        await fixture.model.loadPhoto()

        #expect(fixture.model.backgroundImageData == cached.imageData)
        #expect(fixture.model.state.isGeneratedImage)
        #expect(fixture.model.state.photoStatus == .loaded)
        #expect(fixture.model.seedImageData == fixture.thumbnail)
        #expect(fixture.generator.seedImages.isEmpty)
    }

    @Test func emptyCacheRevealsAnAlbumPhotoWithNoWait() async {
        let fixture = Fixture()

        await fixture.model.loadPhoto()

        #expect(fixture.model.backgroundImageData == fixture.photo)
        #expect(fixture.model.state.isGeneratedImage == false)
        #expect(fixture.generator.seedImages.isEmpty)
    }

    @Test func settingOffDoesNotUseTheCache() async {
        let fixture = Fixture(usesGeneratedImages: false, storedImages: [Fixture.cachedImage()])

        await fixture.model.loadPhoto()

        #expect(fixture.model.backgroundImageData == fixture.photo)
        #expect(fixture.model.state.isGeneratedImage == false)
    }

    @Test func cachedImageOfAnotherStyleIsNotUsed() async {
        let fixture = Fixture(style: .animation, storedImages: [Fixture.cachedImage(style: .sketch)])

        await fixture.model.loadPhoto()

        #expect(fixture.model.backgroundImageData == fixture.photo)
    }

    @Test func oldestCachedImageIsUsedFirst() async {
        let first = Fixture.cachedImage("first")
        let fixture = Fixture(storedImages: [first, Fixture.cachedImage("second")])

        await fixture.model.loadPhoto()

        #expect(fixture.model.backgroundImageData == first.imageData)
    }

    // MARK: - Spinner and countdown

    @Test(arguments: [true, false])
    func countdownWaitsForTheImageToLoad(usesGeneratedImages: Bool) async {
        let fixture = Fixture(usesGeneratedImages: usesGeneratedImages, storedImages: [Fixture.cachedImage()])
        #expect(fixture.model.state.isLoadingImage)

        fixture.model.viewAppeared()
        #expect(fixture.model.state.brushingState == .none)

        await fixture.model.loadPhoto()

        #expect(fixture.model.state.isLoadingImage == false)
        #expect(fixture.model.state.brushingState == .countdown(remaining: 3))
        fixture.model.viewDisappeared()
    }

    @Test func profileWithoutAlbumStartsTheCountdownAtOnce() {
        let fixture = Fixture(albumIdentifier: nil)
        #expect(fixture.model.state.isLoadingImage == false)

        fixture.model.viewAppeared()

        #expect(fixture.model.state.brushingState == .countdown(remaining: 3))
        fixture.model.viewDisappeared()
    }

    @Test func emptyAlbumStartsTheCountdownWithNoPhoto() async {
        let fixture = Fixture(photoIdentifier: nil)
        fixture.model.viewAppeared()

        await fixture.model.loadPhoto()

        #expect(fixture.model.state.photoStatus == .unavailable)
        #expect(fixture.model.state.brushingState == .countdown(remaining: 3))
        fixture.model.viewDisappeared()
    }

    @Test func viewThatClosesDuringTheLoadKeepsTheImageForTheNextBrush() async {
        let cached = Fixture.cachedImage()
        let fixture = Fixture(storedImages: [cached])
        fixture.model.viewAppeared()
        fixture.model.viewDisappeared()

        await fixture.model.loadPhoto()

        #expect(fixture.model.state.brushingState == .none)
        let next = fixture.makeModel()
        await next.loadPhoto()
        #expect(next.backgroundImageData == cached.imageData)
    }

    // MARK: - Images in use

    @Test func brushThatEndsEarlyReleasesItsImage() async {
        let cached = Fixture.cachedImage()
        let fixture = Fixture(storedImages: [cached])
        await fixture.model.loadPhoto()

        fixture.model.viewDisappeared()

        let next = fixture.makeModel()
        await next.loadPhoto()
        #expect(next.backgroundImageData == cached.imageData)
    }

    @Test func imageInUseIsNotGivenToASecondBrush() async {
        let fixture = Fixture(storedImages: [Fixture.cachedImage()])
        await fixture.model.loadPhoto()

        let second = fixture.makeModel()
        await second.loadPhoto()

        #expect(fixture.model.state.isGeneratedImage)
        #expect(second.backgroundImageData == fixture.photo)
    }

    // MARK: - The next image

    @Test func brushingStartPreparesTheNextImage() async {
        await withMainSerialExecutor {
            let cached = Fixture.cachedImage()
            let fixture = Fixture(storedImages: [cached])
            fixture.model.viewAppeared()
            await fixture.model.loadPhoto()
            #expect(fixture.generator.seedImages.isEmpty)

            await fixture.clock.advance(by: .seconds(3))
            #expect(fixture.model.state.brushingState == .brushing(elapsed: 0))
            await Task.megaYield()

            // The fake generator returns at once, so the preparation is already done.
            #expect(fixture.generator.seedImages == [fixture.photo])
            let images = fixture.store.load(fixture.profile.id).map(\.imageData)
            #expect(images == [cached.imageData, fixture.generated])
            fixture.model.viewDisappeared()
        }
    }

    @Test func firstBrushPreparesAnImageForTheSecond() async {
        await withMainSerialExecutor {
            let fixture = Fixture()
            fixture.model.viewAppeared()
            await fixture.model.loadPhoto()
            #expect(fixture.model.state.isGeneratedImage == false)

            await fixture.clock.advance(by: .seconds(3))
            await Task.megaYield()
            fixture.model.viewDisappeared()

            let second = fixture.makeModel()
            await second.loadPhoto()
            #expect(second.backgroundImageData == fixture.generated)
        }
    }

    @Test func brushWithoutBackgroundGenerationPreparesNothing() async {
        await withMainSerialExecutor {
            let fixture = GeneratedImageFixture(storedImages: [Fixture.cachedImage()], preparesImagesDuringBrush: false)
            fixture.model.viewAppeared()
            await fixture.model.loadPhoto()

            await fixture.clock.advance(by: .seconds(3))
            await Task.megaYield()

            #expect(fixture.model.state.brushingState == .brushing(elapsed: 0))
            #expect(fixture.model.state.isGeneratedImage)
            #expect(fixture.generator.seedImages.isEmpty)
            #expect(fixture.store.load(fixture.profile.id).count == 1)
            fixture.model.viewDisappeared()
        }
    }

    @Test func nothingIsPreparedBeforeBrushingStarts() async {
        let fixture = Fixture()
        fixture.model.viewAppeared()
        await fixture.model.loadPhoto()

        #expect(fixture.preparer.isPreparing(fixture.profile.id) == false)
        #expect(fixture.generator.seedImages.isEmpty)
        fixture.model.viewDisappeared()
    }

    // MARK: - Completion

    @Test func completionSavesTheImageLinksTheEventAndEmptiesTheCache() async throws {
        let fixture = Fixture(storedImages: [Fixture.cachedImage()])
        await fixture.model.loadPhoto()

        fixture.completeBrush()
        #expect(fixture.store.load(fixture.profile.id).count == 1)
        await fixture.model.generatedImageSaveTask?.value

        #expect(fixture.photoService.savedImages.images == [Data("cached".utf8)])
        #expect(fixture.model.state.isGeneratedImageSaved)
        #expect(fixture.store.load(fixture.profile.id).isEmpty)
        let event = try #require(fixture.manager.events(for: fixture.profile.id).first)
        #expect(event.photoLocalIdentifier == "seed-cached")
        #expect(event.generatedPhotoLocalIdentifier == "saved-photo")
        #expect(event.displayPhotoLocalIdentifier == "saved-photo")
    }

    @Test func failedSaveAlsoEmptiesTheCache() async throws {
        let fixture = Fixture(savedPhotoIdentifier: nil, storedImages: [Fixture.cachedImage()])
        await fixture.model.loadPhoto()

        fixture.completeBrush()
        await fixture.model.generatedImageSaveTask?.value

        #expect(fixture.model.state.isGeneratedImageSaved == false)
        #expect(fixture.store.load(fixture.profile.id).isEmpty)
        let event = try #require(fixture.manager.events(for: fixture.profile.id).first)
        #expect(event.generatedPhotoLocalIdentifier == nil)
        #expect(event.displayPhotoLocalIdentifier == "seed-cached")
    }

    @Test func albumPhotoIsNotSaved() async {
        let fixture = Fixture()
        await fixture.model.loadPhoto()

        fixture.completeBrush()

        #expect(fixture.model.generatedImageSaveTask == nil)
        #expect(fixture.photoService.savedImages.images.isEmpty)
    }
}
