//
//  GenerationLogTests.swift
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
struct GenerationLogTests {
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

    @Test func logRecordsAGeneration() async throws {
        let preparer = makePreparer()

        _ = await prepare(preparer, generator: FakeImageGenerator(result: .success(generated)))?.value

        let entry = try #require(preparer.log.last)
        #expect(entry.outcome == .generated)
        #expect(entry.profileID == profile.id)
        #expect(entry.detail.hasPrefix("Animation"))
        #expect(entry.duration == 0)
    }

    @Test func logRecordsTheErrorOfAFailure() async throws {
        let preparer = makePreparer()
        let generator = FakeImageGenerator(result: .failure(.failed("conceptsRequirePersonIdentity")))

        _ = await prepare(preparer, generator: generator)?.value

        let entry = try #require(preparer.log.last)
        #expect(entry.outcome == .failed)
        #expect(entry.detail == "Animation: conceptsRequirePersonIdentity")
    }

    @Test func logRecordsAFullCache() async throws {
        let store = PreparedImageStore.inMemory()
        for name in ["a", "b", "c"] { store.save(cached(name), profile.id) }
        let preparer = makePreparer(store: store)

        _ = await prepare(preparer, generator: FakeImageGenerator(result: .success(generated)))?.value

        #expect(preparer.log.last?.outcome == .skipped)
        #expect(preparer.log.last?.detail == "The cache is full (3 images).")
    }

    @Test func logRecordsATimeout() async {
        await withMainSerialExecutor {
            let clock = TestClock()
            let preparer = makePreparer(clock: clock)

            let task = prepare(preparer, generator: FakeImageGenerator(waitsForCancellation: true))
            await Task.megaYield()
            await clock.advance(by: GeneratedImagePreparer.generationTimeout)
            _ = await task?.value

            #expect(preparer.log.last?.outcome == .failed)
            #expect(preparer.log.last?.detail == "Animation: No image after 120 seconds.")
        }
    }

    @Test func logRecordsWhatABrushFound() async {
        let store = PreparedImageStore.inMemory()
        store.save(cached("a"), profile.id)
        store.save(cached("b", style: .sketch), profile.id)
        let preparer = makePreparer(store: store)

        _ = await preparer.takeImage(for: profile)
        _ = await preparer.takeImage(for: profile)

        #expect(preparer.log.map(\.outcome) == [.used, .missed])
        let detail = "The brush found no image. Cached: 2, of another style: 1, in use: 1."
        #expect(preparer.log.last?.detail == detail)
    }

    @Test func progressShowsTheStepOfAPreparation() async throws {
        await withMainSerialExecutor {
            let clock = TestClock()
            let preparer = makePreparer(clock: clock)

            let task = prepare(preparer, generator: FakeImageGenerator(waitsForCancellation: true))
            #expect(preparer.progress[profile.id]?.phase == .checkingCache)
            await Task.megaYield()
            #expect(preparer.progress[profile.id]?.phase == .generating)
            #expect(preparer.progress[profile.id]?.start == testNow)

            await clock.advance(by: GeneratedImagePreparer.generationTimeout)
            _ = await task?.value
            #expect(preparer.progress[profile.id] == nil)
        }
    }

    @Test func logIsKeptAcrossLaunches() async {
        _ = await prepare(makePreparer(), generator: FakeImageGenerator(result: .success(generated)))?.value

        let relaunched = makePreparer()

        #expect(relaunched.log.map(\.outcome) == [.generated])
    }

    @Test func clearLogRemovesOnlyTheProfileEntries() async {
        let preparer = makePreparer()
        let other = Profile(
            name: "Noah", birthday: testBirthday, selectedAlbumIdentifier: "album", usesGeneratedImages: true
        )
        _ = await prepare(preparer, generator: FakeImageGenerator(result: .success(generated)))?.value
        _ = await prepare(preparer, profile: other, generator: FakeImageGenerator(result: .success(generated)))?.value

        preparer.clearLog(for: profile.id)

        #expect(preparer.log.map(\.profileID) == [other.id])
    }
}
