//
//  GeneratedImagePreparer.swift
//  Glisten
//

import Clocks
import Dependencies
import Foundation

// MARK: - Preparer

/// The step that a running preparation is at. The debug section shows it.
public struct PreparationProgress: Equatable, Sendable {
    public enum Phase: String, Equatable, Sendable {
        case checkingCache = "Checking the cache"
        case loadingSeed = "Loading the seed photo"
        case generating = "Generating"
        case saving = "Saving to the cache"
    }

    public var phase: Phase
    /// The start of the preparation.
    public var start: Date
    /// The style that the generator draws. For `.mix`, the drawn style.
    public var style: GeneratedImageStyle
}

/// Makes generated images in the background and keeps them in the `preparedImageStore`.
///
/// A brush never waits for a generation. When it opens, it takes a cached image with
/// `takeImage(for:)`, or it uses an album photo when there is none. While it runs, it starts
/// the preparation of the next image. At the end it calls `finishImage(_:for:)`, which removes
/// the image from the cache. A brush that ends early calls `releaseImage(_:for:)`, so the next
/// brush can use the image.
///
/// One preparer lives for the whole app, in `BrushingActivityServices`. It runs at most one
/// preparation for each profile, and keeps at most `maximumCachedImages` for each profile.
/// A preparation continues when its screen closes. All file reads and writes run off the
/// main actor. Each step that matters goes to `log`.
@MainActor @Observable
public final class GeneratedImagePreparer {
    /// The longest time that one generation can take. A longer generation is cancelled.
    public static let generationTimeout: Duration = .seconds(120)
    /// The most images in the cache for one profile, in use or not. No preparation starts
    /// when the cache has this many.
    public static let maximumCachedImages = 3

    /// The newest log entries, oldest first, for all profiles. Kept across launches.
    public private(set) var log: [GenerationLogEntry] = []
    /// The step of the running preparation of each profile.
    public private(set) var progress: [UUID: PreparationProgress] = [:]

    @ObservationIgnored private var preparations: [UUID: Task<PreparedImage?, Never>] = [:]
    /// The images that brushes use now, for each profile.
    @ObservationIgnored private var imagesInUse: [UUID: Set<UUID>] = [:]
    @ObservationIgnored private let generationLog = GenerationLog()

    @ObservationIgnored @Dependency(\.preparedImageStore) private var store
    @ObservationIgnored @Dependency(\.continuousClock) private var clock
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.withRandomNumberGenerator) private var withRandomNumberGenerator

    public init() {
        log = generationLog.load()
    }

    /// The number of cached images of the profile, in use or not.
    public func cachedImageCount(for profileID: UUID) async -> Int {
        await loadImages(for: profileID).count
    }

    /// Gives the oldest cached image that has the current style and that no brush uses to a
    /// brush, and marks it as in use. Returns nil when there is none.
    public func takeImage(for profile: Profile) async -> PreparedImage? {
        let images = await loadImages(for: profile.id)
        let inUse = imagesInUse[profile.id, default: []]
        guard let image = images.first(where: {
            $0.style == profile.generatedImageStyle && !inUse.contains($0.id)
        }) else {
            let otherStyle = images.filter { $0.style != profile.generatedImageStyle }.count
            addLog(.missed, profile.id, "The brush found no image. Cached: \(images.count), "
                + "of another style: \(otherStyle), in use: \(inUse.count).")
            return nil
        }
        imagesInUse[profile.id, default: []].insert(image.id)
        addLog(.used, profile.id, "The brush took a \(image.style.rawValue) image. Cached: \(images.count).")
        return image
    }

    /// The brush ended early. The image is available again.
    public func releaseImage(_ imageID: UUID, for profileID: UUID) {
        imagesInUse[profileID]?.remove(imageID)
    }

    /// The brush that used the image ended. Removes the image from the cache.
    public func finishImage(_ imageID: UUID, for profileID: UUID) async {
        releaseImage(imageID, for: profileID)
        let store = store
        await Task.detached { store.remove(imageID, profileID) }.value
    }

    /// A random seed photo for the profile and its data, by the usual seed rules. Returns nil
    /// when the profile has no album, or the album has no photo that can be a seed.
    public func seedPhoto(
        for profile: Profile,
        events: [BrushingEvent],
        photoService: any PhotoService
    ) async -> (identifier: String, data: Data)? {
        guard let albumIdentifier = profile.selectedAlbumIdentifier else { return nil }
        return await loadSeed(from: albumIdentifier, events: events, photoService: photoService, profileID: profile.id)
    }

    /// Adds an image that a person made in Image Playground to the cache of the profile.
    /// Returns false, and adds nothing, when the cache is full.
    @discardableResult
    public func addImage(_ data: Data, seedPhotoIdentifier: String, for profile: Profile) async -> Bool {
        let count = await removeOldStyles(for: profile)
        guard count < Self.maximumCachedImages else {
            addLog(.skipped, profile.id, "The cache is full (\(count) images).")
            return false
        }
        let image = PreparedImage(
            imageData: data, seedPhotoIdentifier: seedPhotoIdentifier, style: profile.generatedImageStyle
        )
        let store = store
        await Task.detached { store.save(image, profile.id) }.value
        addLog(.generated, profile.id, "Made in Image Playground, \(data.count / 1_024) KB.")
        return true
    }

    /// Removes all cached images of the profile, also an image in use.
    public func removeAllImages(for profileID: UUID) async {
        let store = store
        await Task.detached { store.removeAll(profileID) }.value
    }

    /// True while a preparation runs for the profile.
    public func isPreparing(_ profileID: UUID) -> Bool {
        preparations[profileID] != nil
    }

    /// Removes the log entries of the profile.
    public func clearLog(for profileID: UUID) {
        log.removeAll { $0.profileID == profileID }
        generationLog.save(log)
    }

    /// Starts a preparation for the profile. Returns the task that makes and stores the image.
    ///
    /// Returns the running task when a preparation already runs. Returns nil and starts
    /// nothing when the profile does not use generated images or has no album. The task
    /// removes cached images of an old style, and makes no image when the cache is full.
    @discardableResult
    public func prepareImage(
        for profile: Profile,
        events: [BrushingEvent],
        photoService: any PhotoService,
        imageGenerator: any ImageGenerator
    ) -> Task<PreparedImage?, Never>? {
        guard profile.usesGeneratedImages, let albumIdentifier = profile.selectedAlbumIdentifier else { return nil }
        if let preparation = preparations[profile.id] { return preparation }

        let drawnStyle = withRandomNumberGenerator { profile.generatedImageStyle.resolved(using: &$0) }
        let start = now
        progress[profile.id] = PreparationProgress(phase: .checkingCache, start: start, style: drawnStyle)
        let task = Task { [store, clock] () -> PreparedImage? in
            defer {
                self.preparations[profile.id] = nil
                self.progress[profile.id] = nil
            }
            let count = await self.removeOldStyles(for: profile)
            guard count < Self.maximumCachedImages else {
                self.addLog(.skipped, profile.id, "The cache is full (\(count) images).")
                return nil
            }
            self.progress[profile.id]?.phase = .loadingSeed
            guard let (seedIdentifier, seed) = await self.loadSeed(
                from: albumIdentifier, events: events, photoService: photoService, profileID: profile.id
            ) else { return nil }
            self.progress[profile.id]?.phase = .generating
            let result = await ImageGeneration.generate(
                from: seed, style: drawnStyle, generator: imageGenerator,
                clock: clock, timeout: Self.generationTimeout
            )
            let data: Data
            switch result {
            case .success(let generated):
                data = generated
            case .failure(let failure):
                self.addLog(.failed, profile.id, "\(drawnStyle.rawValue): \(failure.description)", since: start)
                return nil
            }
            self.progress[profile.id]?.phase = .saving
            let image = PreparedImage(
                imageData: data, seedPhotoIdentifier: seedIdentifier, style: profile.generatedImageStyle
            )
            await Task.detached { store.save(image, profile.id) }.value
            let kilobytes = data.count / 1_024
            self.addLog(.generated, profile.id, "\(drawnStyle.rawValue), \(kilobytes) KB.", since: start)
            return image
        }
        preparations[profile.id] = task
        return task
    }

    /// A random seed photo and its data. Logs the reason when there is none.
    private func loadSeed(
        from albumIdentifier: String,
        events: [BrushingEvent],
        photoService: any PhotoService,
        profileID: UUID
    ) async -> (identifier: String, data: Data)? {
        _ = await photoService.requestAuthorization()
        guard let identifier = SeedPhotoSelection.photoIdentifier(
            from: albumIdentifier, events: events, photoService: photoService
        ) else {
            addLog(.skipped, profileID, "The album has no photo that can be a seed.")
            return nil
        }
        guard let data = await photoService.loadImageData(
            for: identifier,
            targetWidth: SeedPhotoSelection.seedSize,
            targetHeight: SeedPhotoSelection.seedSize
        ) else {
            addLog(.skipped, profileID, "The seed photo did not load.")
            return nil
        }
        return (identifier, data)
    }

    private func addLog(
        _ outcome: GenerationLogEntry.Outcome,
        _ profileID: UUID,
        _ detail: String,
        since start: Date? = nil
    ) {
        let date = now
        log.append(GenerationLogEntry(
            profileID: profileID,
            date: date,
            outcome: outcome,
            detail: detail,
            duration: start.map { date.timeIntervalSince($0) }
        ))
        log = Array(log.suffix(GenerationLog.maximumEntries))
        generationLog.save(log)
    }

    /// Removes the cached images of an old style that no brush uses. Returns the number of
    /// images that stay.
    private func removeOldStyles(for profile: Profile) async -> Int {
        let inUse = imagesInUse[profile.id, default: []]
        let store = store
        return await Task.detached {
            var count = 0
            for image in store.load(profile.id) {
                if image.style != profile.generatedImageStyle, !inUse.contains(image.id) {
                    store.remove(image.id, profile.id)
                } else {
                    count += 1
                }
            }
            return count
        }.value
    }

    private func loadImages(for profileID: UUID) async -> [PreparedImage] {
        let store = store
        return await Task.detached { store.load(profileID) }.value
    }
}
