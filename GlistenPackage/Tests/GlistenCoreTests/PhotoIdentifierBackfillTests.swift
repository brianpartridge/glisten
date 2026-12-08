//
//  PhotoIdentifierBackfillTests.swift
//  GlistenCoreTests
//
//  Issue #96, phase 4: the backfill fills and refreshes the cloud identifiers of the rows whose
//  local identifier resolves on this device. It is safe to run again.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    $0.uuid = .incrementing
    try $0.bootstrapDatabase()
})
struct PhotoIdentifierBackfillTests {
    private let emmaID = UUID(-1)

    // MARK: - Rows

    private func addEmma() {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
    }

    private func insertSelections(_ selections: [ProfileAlbumSelection]) throws {
        try currentDatabase.write { db in try ProfileAlbumSelection.insert { selections }.execute(db) }
    }

    private func storedSelection(_ id: ProfileAlbumSelection.ID) throws -> ProfileAlbumSelection? {
        try currentDatabase.read { db in try ProfileAlbumSelection.find(id).fetchOne(db) }
    }

    private func storedEvent(_ id: BrushingEvent.ID) throws -> BrushingEvent? {
        try currentDatabase.read { db in try BrushingEvent.find(id).fetchOne(db) }
    }

    private func event(_ number: Int, local: String?, cloud: String? = nil) -> BrushingEvent {
        BrushingEvent(
            id: UUID(-(100 + number)),
            profileID: emmaID,
            timestamp: testNow.addingTimeInterval(TimeInterval(-60 * number)),
            photoLocalIdentifier: local,
            photoCloudIdentifier: cloud
        )
    }

    private func album(_ number: Int, local: String, cloud: String? = nil, subtype: Int? = nil) -> ProfileAlbumSelection {
        ProfileAlbumSelection(
            id: UUID(-(10 + number)),
            profileID: emmaID,
            localIdentifier: local,
            cloudIdentifier: cloud,
            smartAlbumSubtype: subtype
        )
    }

    private func run(_ photos: any PhotoService, log: GlistenLog = .none) async -> Int? {
        await withDependencies {
            $0.uuid = .incrementing
        } operation: {
            @Dependency(\.uuid) var uuid
            return await PhotoIdentifierBackfill.run(
                database: currentDatabase,
                photoService: photos,
                log: log,
                makeID: { uuid() }
            )
        }
    }

    // MARK: - Updates (pure)

    @Test
    func updatesFillANullValueAndRefreshADifferentValue() {
        let albums = [
            album(1, local: "album-null"),
            album(2, local: "album-old", cloud: "cloud-old"),
            album(3, local: "album-same", cloud: "cloud-same")
        ]
        let events = [
            event(1, local: "photo-null"),
            event(2, local: "photo-old", cloud: "photo-cloud-old"),
            event(3, local: "photo-same", cloud: "photo-cloud-same")
        ]
        let mappings: [String: PhotoIdentifierMapping] = [
            "album-null": .found("cloud-1"),
            "album-old": .found("cloud-new"),
            "album-same": .found("cloud-same"),
            "photo-null": .found("photo-cloud-1"),
            "photo-old": .found("photo-cloud-new"),
            "photo-same": .found("photo-cloud-same")
        ]

        let updates = PhotoIdentifierBackfill.updates(albums: albums, events: events, mappings: mappings, makeID: { UUID(-999) })

        #expect(updates.albums == [
            .init(id: UUID(-11), localIdentifier: "album-null", cloudIdentifier: "cloud-1"),
            .init(id: UUID(-12), localIdentifier: "album-old", cloudIdentifier: "cloud-new")
        ])
        #expect(updates.events == [
            .init(id: UUID(-101), localIdentifier: "photo-null", cloudIdentifier: "photo-cloud-1"),
            .init(id: UUID(-102), localIdentifier: "photo-old", cloudIdentifier: "photo-cloud-new")
        ])
    }

    @Test
    func updatesSkipEachMappingThatIsNotFound() {
        let albums = [
            album(1, local: "album-other-device", cloud: "cloud-kept"),
            album(2, local: "album-failed"),
            album(3, local: "album-smart", subtype: 203)
        ]
        let events = [
            event(1, local: "photo-other-device", cloud: "photo-cloud-kept"),
            event(2, local: "photo-multiple"),
            event(3, local: nil)
        ]
        let mappings: [String: PhotoIdentifierMapping] = [
            "album-other-device": .notFound,
            "album-failed": .failed,
            "album-smart": .found("smart-cloud-is-local"),
            "photo-other-device": .notFound,
            "photo-multiple": .multipleFound(["a", "b"])
        ]

        let updates = PhotoIdentifierBackfill.updates(albums: albums, events: events, mappings: mappings, makeID: { UUID(-999) })

        #expect(updates.isEmpty)
    }

    // MARK: - Run

    @Test
    func runFillsTheRowsThatResolveHereAndASecondRunWritesNothing() async throws {
        addEmma()
        try insertSelections([
            album(1, local: "album-here"),
            album(2, local: "album-other-device"),
            album(3, local: "album-smart", subtype: 203)
        ])
        insertEvent(event(1, local: "photo-here"))
        insertEvent(event(2, local: "photo-other-device"))
        insertEvent(event(3, local: nil))
        let photos = FakePhotoService(cloudIdentifiersByLocalIdentifier: [
            "album-here": "cloud-album",
            "album-smart": "smart-cloud-is-local",
            "photo-here": "cloud-photo"
        ])

        #expect(await run(photos) == 2)

        #expect(try storedSelection(UUID(-11))?.cloudIdentifier == "cloud-album")
        #expect(try storedSelection(UUID(-12))?.cloudIdentifier == nil)
        #expect(try storedSelection(UUID(-13))?.cloudIdentifier == nil)
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == "cloud-photo")
        #expect(try storedEvent(UUID(-102))?.photoCloudIdentifier == nil)
        #expect(try storedEvent(UUID(-103))?.photoCloudIdentifier == nil)

        // The second run finds each value current, so it writes nothing.
        #expect(await run(photos) == 0)
        #expect(try storedSelection(UUID(-11))?.cloudIdentifier == "cloud-album")
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == "cloud-photo")
    }

    @Test
    func runRefreshesACloudIdentifierThatChangedAndASecondRunWritesNothing() async throws {
        addEmma()
        try insertSelections([album(1, local: "album-here", cloud: "cloud-before-upload")])
        insertEvent(event(1, local: "photo-here", cloud: "photo-before-upload"))
        let photos = FakePhotoService(cloudIdentifiersByLocalIdentifier: [
            "album-here": "cloud-after-upload",
            "photo-here": "photo-after-upload"
        ])

        #expect(await run(photos) == 2)
        #expect(try storedSelection(UUID(-11))?.cloudIdentifier == "cloud-after-upload")
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == "photo-after-upload")

        #expect(await run(photos) == 0)
        #expect(try storedSelection(UUID(-11))?.cloudIdentifier == "cloud-after-upload")
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == "photo-after-upload")
    }

    @Test
    func runNeverClearsAStoredCloudIdentifier() async throws {
        addEmma()
        try insertSelections([
            album(1, local: "album-other-device", cloud: "cloud-a"),
            album(2, local: "album-failed", cloud: "cloud-b")
        ])
        insertEvent(event(1, local: "photo-other-device", cloud: "photo-a"))
        let photos = FakePhotoService(failedMappings: ["album-failed": .failed])

        #expect(await run(photos) == 0)
        #expect(try storedSelection(UUID(-11))?.cloudIdentifier == "cloud-a")
        #expect(try storedSelection(UUID(-12))?.cloudIdentifier == "cloud-b")
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == "photo-a")
    }

    @Test
    func runWithNoPhotoAccessChangesNothing() async throws {
        addEmma()
        try insertSelections([album(1, local: "album-here")])
        insertEvent(event(1, local: "photo-here"))
        let photos = FakePhotoService(
            authorizationGranted: false,
            cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-album", "photo-here": "cloud-photo"]
        )

        #expect(await run(photos) == nil)
        #expect(try storedSelection(UUID(-11))?.cloudIdentifier == nil)
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == nil)
    }

    @Test
    func runWithNoRowsWritesNothing() async {
        #expect(await run(FakePhotoService()) == 0)
    }

    // MARK: - Album columns from before #96

    private func addProfile(_ number: Int, album: String?) {
        insertProfile(Profile(id: UUID(-(200 + number)), name: "Kid \(number)", birthday: testBirthday, selectedAlbumIdentifier: album))
    }

    private func storedSelections(of profileNumber: Int) throws -> [ProfileAlbumSelection] {
        let profileID = UUID(-(200 + profileNumber))
        return try currentDatabase.read { db in
            try ProfileAlbumSelection.where { $0.profileID.eq(profileID) }.fetchAll(db)
        }
    }

    @Test
    func runAddsOneEntryForAnAlbumColumnThatResolvesHereAndASecondRunAddsNothing() async throws {
        addProfile(1, album: "album-here")
        addProfile(2, album: "album-smart")
        addProfile(3, album: "album-other-device")
        addProfile(4, album: nil)
        let photos = FakePhotoService(
            albumAvailabilities: ["album-other-device": .notFound],
            cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-album", "album-smart": "smart-cloud-is-local"],
            smartAlbumSubtypesByLocalIdentifier: ["album-smart": 203]
        )

        #expect(await run(photos) == 2)

        let here = try #require(try storedSelections(of: 1).first)
        #expect(try storedSelections(of: 1).count == 1)
        #expect(here.localIdentifier == "album-here")
        #expect(here.cloudIdentifier == "cloud-album")
        #expect(here.smartAlbumSubtype == nil)
        #expect(here.createdAt == nil)
        let smart = try #require(try storedSelections(of: 2).first)
        #expect(smart.localIdentifier == "album-smart")
        #expect(smart.cloudIdentifier == nil)
        #expect(smart.smartAlbumSubtype == 203)
        #expect(try storedSelections(of: 3).isEmpty)
        #expect(try storedSelections(of: 4).isEmpty)

        #expect(await run(photos) == 0)
        #expect(try storedSelections(of: 1).count == 1)
        #expect(try storedSelections(of: 2).count == 1)
    }

    @Test
    func anEntryWithNoCloudIdentifierIsFilledByALaterRun() async throws {
        addProfile(1, album: "album-here")
        let failing = FakePhotoService(failedMappings: ["album-here": .failed])

        #expect(await run(failing) == 1)
        #expect(try storedSelections(of: 1).first?.cloudIdentifier == nil)

        #expect(await run(FakePhotoService(cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-album"])) == 1)
        #expect(try storedSelections(of: 1).count == 1)
        #expect(try storedSelections(of: 1).first?.cloudIdentifier == "cloud-album")
    }

    @Test
    func aProfileWithAnEntryGetsNoEntryForItsAlbumColumn() async throws {
        addProfile(1, album: "album-column")
        try insertSelections([
            ProfileAlbumSelection(id: UUID(-31), profileID: UUID(-201), localIdentifier: "album-other-device")
        ])
        let photos = FakePhotoService(albumAvailabilities: ["album-other-device": .notFound])

        #expect(await run(photos) == 0)
        #expect(try storedSelections(of: 1).map(\.id) == [UUID(-31)])
    }

    @Test
    func insertForAlbumColumnAddsNothingWhenTheProfileChanged() throws {
        addProfile(1, album: "album-new")
        let entry = ProfileAlbumSelection(id: UUID(-31), profileID: UUID(-201), localIdentifier: "album-old")
        let missing = ProfileAlbumSelection(id: UUID(-32), profileID: UUID(-299), localIdentifier: "album-old")

        let inserted = try currentDatabase.write { db in
            [
                try AlbumSelectionWrites.insertForAlbumColumn(entry, in: db),
                try AlbumSelectionWrites.insertForAlbumColumn(missing, in: db)
            ]
        }

        #expect(inserted == [false, false])
        #expect(try storedSelections(of: 1).isEmpty)
    }

    // MARK: - Writes

    @Test
    func setCloudIdentifierChangesOnlyARowThatStillHasTheLocalIdentifier() throws {
        addEmma()
        try insertSelections([album(1, local: "album-new-local"), album(2, local: "album-smart", subtype: 203)])
        insertEvent(event(1, local: "photo-new-local"))

        let changed = try currentDatabase.write { db in
            [
                try AlbumSelectionWrites.setCloudIdentifier("cloud", of: UUID(-11), localIdentifier: "album-old-local", in: db),
                try AlbumSelectionWrites.setCloudIdentifier("cloud", of: UUID(-12), localIdentifier: "album-smart", in: db),
                try AlbumSelectionWrites.setCloudIdentifier("cloud", of: UUID(-19), localIdentifier: "album-gone", in: db),
                try EventWrites.setPhotoCloudIdentifier("cloud", of: UUID(-101), localIdentifier: "photo-old-local", in: db),
                try EventWrites.setPhotoCloudIdentifier("cloud", of: UUID(-109), localIdentifier: "photo-gone", in: db)
            ]
        }

        #expect(changed == [false, false, false, false, false])
        #expect(try storedSelection(UUID(-11))?.cloudIdentifier == nil)
        #expect(try storedSelection(UUID(-12))?.cloudIdentifier == nil)
        #expect(try storedSelection(UUID(-19)) == nil)
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == nil)
        #expect(try storedEvent(UUID(-109)) == nil)
    }

    @Test
    func setCloudIdentifierWithTheSameValueReportsNoChange() throws {
        addEmma()
        try insertSelections([album(1, local: "album", cloud: "cloud")])
        insertEvent(event(1, local: "photo", cloud: "cloud"))

        let changed = try currentDatabase.write { db in
            [
                try AlbumSelectionWrites.setCloudIdentifier("cloud", of: UUID(-11), localIdentifier: "album", in: db),
                try EventWrites.setPhotoCloudIdentifier("cloud", of: UUID(-101), localIdentifier: "photo", in: db)
            ]
        }

        #expect(changed == [false, false])
    }

    @Test
    func aFailedWriteIsLoggedAndChangesNothing() async throws {
        addEmma()
        insertEvent(event(1, local: "photo-here"))
        // A trigger that rejects each update of the column makes the write fail.
        try await currentDatabase.write { db in
            try #sql(
                """
                CREATE TEMPORARY TRIGGER "rejectPhotoCloudIdentifier"
                BEFORE UPDATE OF "photoCloudIdentifier" ON "brushingEvents"
                BEGIN SELECT RAISE(ABORT, 'rejected'); END
                """
            )
            .execute(db)
        }
        let recorder = LogRecorder()
        let photos = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["photo-here": "cloud-photo"])

        #expect(await run(photos, log: recorder.log) == nil)
        #expect(recorder.entries.map(\.message) == ["The photo identifier backfill write failed."])
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == nil)
    }

    // MARK: - Runner

    @Test
    func theRunnerClearsTheCacheWaitsForTheFirstFetchThenRuns() async throws {
        addEmma()
        insertEvent(event(1, local: "photo-here"))
        let cache = PhotoIdentifierCache()
        cache.store(localMappings: ["cloud-x": .found("local-x")])
        let sync = AsyncStream.makeStream(of: Void.self)
        let entered = AsyncStream.makeStream(of: Void.self)
        let runner = PhotoIdentifierBackfillRunner(
            photoService: FakePhotoService(cloudIdentifiersByLocalIdentifier: ["photo-here": "cloud-photo"]),
            cache: cache,
            waitForFirstFetch: {
                entered.continuation.yield()
                for await _ in sync.stream { return }
            }
        )

        let firstRun = Task { await runner.appBecameActive() }
        try await nextValue(of: entered.stream)
        #expect(cache.count == 0)
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == nil)

        // A second activation while the first pass waits clears the cache and starts no pass.
        cache.store(localMappings: ["cloud-y": .found("local-y")])
        #expect(await runner.appBecameActive() == nil)
        #expect(cache.count == 0)

        sync.continuation.yield()
        #expect(await firstRun.value == 1)
        #expect(try storedEvent(UUID(-101))?.photoCloudIdentifier == "cloud-photo")

        // A later activation runs again, and finds each value current.
        sync.continuation.yield()
        #expect(await runner.appBecameActive() == 0)
    }

    @Test
    func appBecameActiveRunsTheBackfill() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        addEmma()
        try insertSelections([album(1, local: "album-here")])
        let model = AppModel(
            makeProfileListViewModel: {
                ProfileListViewModel(navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
            },
            notificationScheduler: FakeNotificationScheduler(),
            photoIdentifierBackfill: PhotoIdentifierBackfillRunner(
                photoService: FakePhotoService(cloudIdentifiersByLocalIdentifier: ["album-here": "cloud-album"]),
                cache: nil,
                waitForFirstFetch: {}
            ),
            automaticBackupDirectory: directory.url,
            appVersion: "1.0",
            appBuild: "1"
        )

        await model.appBecameActive()

        #expect(try storedSelection(UUID(-11))?.cloudIdentifier == "cloud-album")
    }
}

// MARK: - Cache

/// A photo service that records each cloud-to-local mapping call. Each call goes to `base`.
@MainActor
private final class RecordingPhotoService: PhotoService {
    /// A test changes it to delete a photo or an album while the cache holds it.
    var base: FakePhotoService
    private(set) var cloudToLocalCalls: [[String]] = []

    init(base: FakePhotoService) {
        self.base = base
    }

    func localIdentifiers(forCloudIdentifiers cloudIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        cloudToLocalCalls.append(cloudIdentifiers)
        return await base.localIdentifiers(forCloudIdentifiers: cloudIdentifiers)
    }

    func requestAuthorization() async -> Bool { await base.requestAuthorization() }
    func hasPhotoLibraryAccess() -> Bool { base.hasPhotoLibraryAccess() }
    func getAlbumTitle(for identifier: String) -> String? { base.getAlbumTitle(for: identifier) }
    func albumAvailability(for identifier: String) -> AlbumAvailability { base.albumAvailability(for: identifier) }
    func getRandomPhotoIdentifier(
        from albumIdentifier: String,
        viewedIdentifiers: [String],
        recentlyUsedIdentifiers: [String]
    ) -> String? {
        base.getRandomPhotoIdentifier(
            from: albumIdentifier,
            viewedIdentifiers: viewedIdentifiers,
            recentlyUsedIdentifiers: recentlyUsedIdentifiers
        )
    }
    func loadImageData(for localIdentifier: String, targetWidth: Double, targetHeight: Double) async -> Data? {
        await base.loadImageData(for: localIdentifier, targetWidth: targetWidth, targetHeight: targetHeight)
    }
    func loadThumbnailData(for localIdentifier: String) async -> Data? { await base.loadThumbnailData(for: localIdentifier) }
    func cloudIdentifiers(forLocalIdentifiers localIdentifiers: [String]) async -> [String: PhotoIdentifierMapping] {
        await base.cloudIdentifiers(forLocalIdentifiers: localIdentifiers)
    }
    func smartAlbumSubtype(forAlbum localIdentifier: String) -> Int? { base.smartAlbumSubtype(forAlbum: localIdentifier) }
    func smartAlbumLocalIdentifier(forSubtype subtype: Int) -> String? { base.smartAlbumLocalIdentifier(forSubtype: subtype) }
    func photoExists(localIdentifier: String) -> Bool { base.photoExists(localIdentifier: localIdentifier) }
}

@MainActor
struct PhotoIdentifierCacheTests {
    private func makeService(cache: PhotoIdentifierCache) -> (CachingPhotoService, RecordingPhotoService) {
        let recording = RecordingPhotoService(base: FakePhotoService(
            cloudIdentifiersByLocalIdentifier: ["local-a": "cloud-a", "local-b1": "cloud-b", "local-b2": "cloud-b"],
            failedMappings: ["cloud-failed": .failed]
        ))
        return (CachingPhotoService(base: recording, cache: cache), recording)
    }

    @Test
    func aResolvedMappingIsAnsweredFromTheCache() async {
        let cache = PhotoIdentifierCache()
        let (service, recording) = makeService(cache: cache)

        let first = await service.localIdentifiers(forCloudIdentifiers: ["cloud-a", "cloud-b"])
        let second = await service.localIdentifiers(forCloudIdentifiers: ["cloud-b", "cloud-a"])

        let expected: [String: PhotoIdentifierMapping] = [
            "cloud-a": .found("local-a"),
            "cloud-b": .multipleFound(["local-b1", "local-b2"])
        ]
        #expect(first == expected)
        #expect(second == expected)
        #expect(recording.cloudToLocalCalls == [["cloud-a", "cloud-b"]])
    }

    @Test
    func aMappingThatDidNotResolveIsMappedAgain() async {
        let cache = PhotoIdentifierCache()
        let (service, recording) = makeService(cache: cache)

        _ = await service.localIdentifiers(forCloudIdentifiers: ["cloud-a", "cloud-missing", "cloud-failed"])
        let second = await service.localIdentifiers(forCloudIdentifiers: ["cloud-a", "cloud-missing", "cloud-failed"])

        #expect(second == ["cloud-a": .found("local-a"), "cloud-missing": .notFound, "cloud-failed": .failed])
        #expect(recording.cloudToLocalCalls == [
            ["cloud-a", "cloud-failed", "cloud-missing"],
            ["cloud-failed", "cloud-missing"]
        ])
        #expect(cache.count == 1)
    }

    @Test
    func screensShareOneCacheAndAClearMapsAgain() async {
        let cache = PhotoIdentifierCache()
        let (first, recording) = makeService(cache: cache)
        let second = CachingPhotoService(base: recording, cache: cache)

        _ = await first.localIdentifiers(forCloudIdentifiers: ["cloud-a"])
        _ = await second.localIdentifiers(forCloudIdentifiers: ["cloud-a"])
        #expect(recording.cloudToLocalCalls == [["cloud-a"]])

        cache.removeAll()
        _ = await second.localIdentifiers(forCloudIdentifiers: ["cloud-a"])
        #expect(recording.cloudToLocalCalls == [["cloud-a"], ["cloud-a"]])
    }

    @Test
    func aMappingThatStartedBeforeAClearStoresNothing() async throws {
        let cache = PhotoIdentifierCache()
        let gated = FakeGatedPhotoService(
            base: FakePhotoService(cloudIdentifiersByLocalIdentifier: ["local-a": "cloud-a"]),
            gatesCloudToLocal: true
        )
        let service = CachingPhotoService(base: gated, cache: cache)

        let request = Task { await service.localIdentifiers(forCloudIdentifiers: ["cloud-a"]) }
        try await nextValue(of: gated.entered)
        cache.removeAll()
        gated.open()

        #expect(await request.value == ["cloud-a": .found("local-a")])
        #expect(cache.count == 0)
    }

    @Test
    func aHitOfADeletedPhotoIsRemovedAndMappedAgain() async {
        let cache = PhotoIdentifierCache()
        let (service, recording) = makeService(cache: cache)
        _ = await service.localIdentifiers(forCloudIdentifiers: ["cloud-a", "cloud-b"])

        recording.base.cloudIdentifiersByLocalIdentifier["local-a"] = nil
        recording.base.albumAvailabilities["local-a"] = .notFound
        let second = await service.localIdentifiers(forCloudIdentifiers: ["cloud-a", "cloud-b"])

        #expect(second == ["cloud-a": .notFound, "cloud-b": .multipleFound(["local-b1", "local-b2"])])
        #expect(recording.cloudToLocalCalls == [["cloud-a", "cloud-b"], ["cloud-a"]])
        #expect(cache.localMapping(forCloudIdentifier: "cloud-a") == nil)
    }

    @Test
    func aMultipleHitWithOneDeletedPhotoIsMappedAgain() async {
        let cache = PhotoIdentifierCache()
        let (service, recording) = makeService(cache: cache)
        _ = await service.localIdentifiers(forCloudIdentifiers: ["cloud-b"])

        recording.base.cloudIdentifiersByLocalIdentifier["local-b2"] = nil
        recording.base.albumAvailabilities["local-b2"] = .notFound
        let second = await service.localIdentifiers(forCloudIdentifiers: ["cloud-b"])

        #expect(second == ["cloud-b": .found("local-b1")])
        #expect(recording.cloudToLocalCalls == [["cloud-b"], ["cloud-b"]])
        #expect(cache.localMapping(forCloudIdentifier: "cloud-b") == .found("local-b1"))
    }

    @Test
    func aHitOfAnAlbumOnThisDeviceIsAnsweredFromTheCache() async {
        let cache = PhotoIdentifierCache()
        let (service, recording) = makeService(cache: cache)
        _ = await service.localIdentifiers(forCloudIdentifiers: ["cloud-a"])

        // No photo has the local identifier now, but an album has it.
        recording.base.cloudIdentifiersByLocalIdentifier["local-a"] = nil
        let second = await service.localIdentifiers(forCloudIdentifiers: ["cloud-a"])

        #expect(second == ["cloud-a": .found("local-a")])
        #expect(recording.cloudToLocalCalls == [["cloud-a"]])
    }

    @Test
    func anEmptyRequestDoesNotCallPhotos() async {
        let (service, recording) = makeService(cache: PhotoIdentifierCache())

        #expect(await service.localIdentifiers(forCloudIdentifiers: []).isEmpty)
        #expect(recording.cloudToLocalCalls.isEmpty)
    }
}

// MARK: - First sync wait

@MainActor @Observable
private final class Flag {
    var isOn = false
}

@MainActor
struct FirstFetchWaitTests {
    @Test
    func theWaitEndsAtTheTimeLimit() async {
        let flag = Flag()
        // An immediate clock ends each sleep at once, so the time limit ends the wait.
        await waitForCondition(timeout: .seconds(60), clock: ImmediateClock()) { flag.isOn }
        #expect(!flag.isOn)
    }

    @Test
    func theWaitEndsWhenTheConditionBecomesTrue() async throws {
        let flag = Flag()
        let reads = AsyncStream.makeStream(of: Bool.self)
        // A test clock that never advances never ends the wait, so only the condition can.
        let clock = TestClock()
        let wait = Task {
            await waitForCondition(timeout: .seconds(60), clock: clock) {
                reads.continuation.yield(flag.isOn)
                return flag.isOn
            }
        }
        // The first read is the check before the wait. The second read is the first value of
        // the observation, so the observation runs before the flag changes.
        #expect(try await nextValue(of: reads.stream) == false)
        #expect(try await nextValue(of: reads.stream) == false)

        flag.isOn = true

        try await waitForEnd(of: wait)
        #expect(flag.isOn)
    }

    @Test
    func aControllerWithNoEngineDoesNotWait() async {
        let controller = SyncController(appVersion: "1.0", appBuild: "1")
        // A test clock that never advances: only the check of the engine can end the wait.
        await withDependencies {
            $0.continuousClock = TestClock()
        } operation: {
            await controller.waitForFirstFetchEnd(timeout: .seconds(60))
        }
        #expect(!controller.isRunning)
    }
}
