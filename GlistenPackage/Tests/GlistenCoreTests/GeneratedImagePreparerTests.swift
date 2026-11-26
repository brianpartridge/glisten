//
//  GeneratedImagePreparerTests.swift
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
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))
})
@MainActor
struct GeneratedImagePreparerTests {
    private let profile = Profile(
        name: "Emma", birthday: testBirthday, selectedAlbumIdentifier: "album", usesGeneratedImages: true
    )
    private let photoService = FakePhotoService(photoIdentifier: "photo", imageData: Data("photo".utf8))
    private let generated = Data("generated".utf8)

    private func makePreparer(
        store: PreparedImageStore = .inMemory(),
        clock: TestClock<Duration> = TestClock()
    ) -> GeneratedImagePreparer {
        withDependencies {
            $0.preparedImageStore = store
            $0.continuousClock = clock
            $0.date.now = testNow
        } operation: {
            GeneratedImagePreparer()
        }
    }

    private func prepare(
        _ preparer: GeneratedImagePreparer,
        profile: Profile? = nil,
        events: [BrushingEvent] = [],
        generator: FakeImageGenerator
    ) -> Task<PreparedImage?, Never>? {
        preparer.prepareImage(
            for: profile ?? self.profile, events: events, photoService: photoService, imageGenerator: generator
        )
    }

    private func cached(_ name: String, style: GeneratedImageStyle = .animation) -> PreparedImage {
        PreparedImage(imageData: Data(name.utf8), seedPhotoIdentifier: "seed", style: style)
    }

    // MARK: - Preparation

    @Test func preparationStoresTheImage() async throws {
        let store = PreparedImageStore.inMemory()
        let preparer = makePreparer(store: store)

        let task = try #require(prepare(preparer, generator: FakeImageGenerator(result: .success(generated))))
        #expect(preparer.isPreparing(profile.id))
        let image = try #require(await task.value)

        #expect(image.imageData == generated)
        #expect(image.seedPhotoIdentifier == "photo")
        #expect(image.style == .animation)
        #expect(store.load(profile.id) == [image])
        #expect(preparer.isPreparing(profile.id) == false)
    }

    @Test func secondCallJoinsTheRunningPreparation() async throws {
        let preparer = makePreparer()
        let generator = FakeImageGenerator(result: .success(generated))

        let first = try #require(prepare(preparer, generator: generator))
        #expect(prepare(preparer, generator: generator) == first)
        _ = await first.value

        #expect(generator.seedImages.count == 1)
    }

    @Test func fullCacheMakesNoImage() async throws {
        let store = PreparedImageStore.inMemory()
        for name in ["a", "b", "c"] { store.save(cached(name), profile.id) }
        let preparer = makePreparer(store: store)
        let generator = FakeImageGenerator(result: .success(generated))

        let task = try #require(prepare(preparer, generator: generator))

        #expect(await task.value == nil)
        #expect(generator.seedImages.isEmpty)
        #expect(store.load(profile.id).count == GeneratedImagePreparer.maximumCachedImages)
    }

    @Test func cacheBelowTheCapMakesAnImage() async throws {
        let store = PreparedImageStore.inMemory()
        for name in ["a", "b"] { store.save(cached(name), profile.id) }
        let preparer = makePreparer(store: store)

        let task = try #require(prepare(preparer, generator: FakeImageGenerator(result: .success(generated))))
        _ = await task.value

        #expect(store.load(profile.id).count == 3)
    }

    @Test func profileWithoutTheSettingStartsNoPreparation() {
        var profile = profile
        profile.usesGeneratedImages = false

        #expect(prepare(makePreparer(), profile: profile, generator: FakeImageGenerator()) == nil)
    }

    @Test func savedGeneratedImagesAreNeverSeeds() async throws {
        let generator = FakeImageGenerator(result: .success(generated))
        let event = BrushingEvent(
            profileID: profile.id, timestamp: testNow, photoLocalIdentifier: "seed",
            generatedPhotoLocalIdentifier: "photo"
        )

        let task = try #require(prepare(makePreparer(), events: [event], generator: generator))

        #expect(await task.value == nil)
        #expect(generator.seedImages.isEmpty)
    }

    @Test func failedGenerationStoresNothing() async throws {
        let store = PreparedImageStore.inMemory()
        let preparer = makePreparer(store: store)

        let task = try #require(prepare(preparer, generator: FakeImageGenerator()))
        _ = await task.value

        #expect(store.load(profile.id).isEmpty)
        #expect(preparer.isPreparing(profile.id) == false)
    }

    @Test func generationThatHangsIsCancelledAtTheTimeout() async throws {
        await withMainSerialExecutor {
            let clock = TestClock()
            let store = PreparedImageStore.inMemory()
            let preparer = makePreparer(store: store, clock: clock)

            let task = prepare(preparer, generator: FakeImageGenerator(waitsForCancellation: true))
            await Task.megaYield()
            await clock.advance(by: GeneratedImagePreparer.generationTimeout)

            #expect(await task?.value == nil)
            #expect(preparer.isPreparing(profile.id) == false)
            #expect(store.load(profile.id).isEmpty)
        }
    }

    @Test func generatorGetsTheProfileStyle() async throws {
        var profile = profile
        profile.generatedImageStyle = .sketch
        let generator = FakeImageGenerator(result: .success(generated))

        _ = await prepare(makePreparer(), profile: profile, generator: generator)?.value

        #expect(generator.styles == [.sketch])
    }

    @Test func mixGivesTheGeneratorADrawableStyle() async throws {
        var profile = profile
        profile.generatedImageStyle = .mix
        let generator = FakeImageGenerator(result: .success(generated))

        let image = await prepare(makePreparer(), profile: profile, generator: generator)?.value

        try #require(generator.styles.count == 1)
        #expect(GeneratedImageStyle.drawableStyles.contains(generator.styles[0]))
        #expect(image?.style == .mix)
    }

    @Test func preparationRemovesImagesOfAnOldStyle() async throws {
        let store = PreparedImageStore.inMemory()
        store.save(cached("old", style: .sketch), profile.id)
        let preparer = makePreparer(store: store)

        _ = await prepare(preparer, generator: FakeImageGenerator(result: .success(generated)))?.value

        #expect(store.load(profile.id).map(\.style) == [.animation])
    }

    @Test func oldStyleImageInUseIsKept() async throws {
        var sketchProfile = profile
        sketchProfile.generatedImageStyle = .sketch
        let store = PreparedImageStore.inMemory()
        let inUse = cached("in-use", style: .sketch)
        store.save(inUse, profile.id)
        let preparer = makePreparer(store: store)
        _ = await preparer.takeImage(for: sketchProfile)

        _ = await prepare(preparer, generator: FakeImageGenerator(result: .success(generated)))?.value

        #expect(store.load(profile.id).map(\.style) == [.sketch, .animation])
    }

    // MARK: - Images in use

    @Test func takeImageGivesTheOldestImageOneTime() async {
        let store = PreparedImageStore.inMemory()
        let first = cached("first")
        let second = cached("second")
        store.save(first, profile.id)
        store.save(second, profile.id)
        let preparer = makePreparer(store: store)

        #expect(await preparer.takeImage(for: profile) == first)
        #expect(await preparer.takeImage(for: profile) == second)
        #expect(await preparer.takeImage(for: profile) == nil)
    }

    @Test func releasedImageCanBeTakenAgain() async {
        let store = PreparedImageStore.inMemory()
        let image = cached("a")
        store.save(image, profile.id)
        let preparer = makePreparer(store: store)
        _ = await preparer.takeImage(for: profile)

        preparer.releaseImage(image.id, for: profile.id)

        #expect(await preparer.takeImage(for: profile) == image)
    }

    @Test func imageInUseDoesNotStopTheNextPreparation() async throws {
        let store = PreparedImageStore.inMemory()
        store.save(cached("in-use"), profile.id)
        let preparer = makePreparer(store: store)
        _ = await preparer.takeImage(for: profile)

        let next = await prepare(preparer, generator: FakeImageGenerator(result: .success(generated)))?.value

        #expect(store.load(profile.id).count == 2)
        #expect(await preparer.takeImage(for: profile) == next)
    }

    @Test func finishImageRemovesItFromTheCache() async {
        let store = PreparedImageStore.inMemory()
        let image = cached("a")
        store.save(image, profile.id)
        let preparer = makePreparer(store: store)
        _ = await preparer.takeImage(for: profile)

        await preparer.finishImage(image.id, for: profile.id)

        #expect(store.load(profile.id).isEmpty)
    }

    // MARK: - Timeout

    @Test func valueReturnsNilAtTheTimeout() async {
        await withMainSerialExecutor {
            let clock = TestClock()
            let task = Task<Int?, Never> {
                try? await clock.sleep(for: .seconds(60))
                return 1
            }
            let wait = Task { await ImageGeneration.value(of: task, timeout: .seconds(10), clock: clock) }
            await clock.advance(by: .seconds(10))
            #expect(await wait.value == nil)
            await clock.advance(by: .seconds(50))
            #expect(await task.value == 1)
        }
    }
}
