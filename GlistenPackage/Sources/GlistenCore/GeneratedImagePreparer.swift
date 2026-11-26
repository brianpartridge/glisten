//
//  GeneratedImagePreparer.swift
//  Glisten
//

import Clocks
import Dependencies
import Foundation
import Synchronization

// MARK: - Prepared image

/// A generated image in the cache. It waits there for a brush of its profile, and stays there
/// during that brush. The brush saves it to the photo library at the end, then removes it.
public struct PreparedImage: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var imageData: Data
    /// The album photo that was the seed.
    public var seedPhotoIdentifier: String
    /// The profile's style setting when the image was made. For `.mix`, this is `.mix`.
    /// A brush does not use an image whose style is not the current setting.
    public var style: GeneratedImageStyle

    public init(id: UUID = UUID(), imageData: Data, seedPhotoIdentifier: String, style: GeneratedImageStyle) {
        self.id = id
        self.imageData = imageData
        self.seedPhotoIdentifier = seedPhotoIdentifier
        self.style = style
    }
}

/// Keeps the prepared images of each profile. The live value writes files in the Caches
/// folder, so the system can delete them when it needs space. Tests and previews keep the
/// images in memory.
public struct PreparedImageStore: Sendable {
    /// The images of the profile, oldest first.
    public var load: @Sendable (_ profileID: UUID) -> [PreparedImage]
    public var save: @Sendable (_ image: PreparedImage, _ profileID: UUID) -> Void
    public var remove: @Sendable (_ imageID: UUID, _ profileID: UUID) -> Void
    public var removeAll: @Sendable (_ profileID: UUID) -> Void
    /// The profiles that have a folder in the cache.
    public var profileIDs: @Sendable () -> [UUID]

    public init(
        load: @escaping @Sendable (UUID) -> [PreparedImage],
        save: @escaping @Sendable (PreparedImage, UUID) -> Void,
        remove: @escaping @Sendable (UUID, UUID) -> Void,
        removeAll: @escaping @Sendable (UUID) -> Void,
        profileIDs: @escaping @Sendable () -> [UUID]
    ) {
        self.load = load
        self.save = save
        self.remove = remove
        self.removeAll = removeAll
        self.profileIDs = profileIDs
    }

    /// A store in memory. Each call makes a new, empty store.
    public static func inMemory() -> Self {
        let images = Mutex<[UUID: [PreparedImage]]>([:])
        return Self(
            load: { profileID in images.withLock { $0[profileID] ?? [] } },
            save: { image, profileID in images.withLock { $0[profileID, default: []].append(image) } },
            remove: { imageID, profileID in images.withLock { $0[profileID]?.removeAll { $0.id == imageID } } },
            removeAll: { profileID in _ = images.withLock { $0.removeValue(forKey: profileID) } },
            profileIDs: { images.withLock { Array($0.keys) } }
        )
    }

    /// A store with one folder for each profile in `directory`, and one JSON file for each
    /// image. A read or write error acts as an empty store, because the brush then generates
    /// a new image.
    public static func files(in directory: URL) -> Self {
        @Sendable func folder(for profileID: UUID) -> URL {
            directory.appendingPathComponent(profileID.uuidString, isDirectory: true)
        }
        @Sendable func url(for imageID: UUID, profileID: UUID) -> URL {
            folder(for: profileID).appendingPathComponent("\(imageID.uuidString).json")
        }
        return Self(
            load: { profileID in
                let files = (try? FileManager.default.contentsOfDirectory(
                    at: folder(for: profileID),
                    includingPropertiesForKeys: [.creationDateKey]
                )) ?? []
                let dated = files.compactMap { file -> (Date, PreparedImage)? in
                    guard
                        let data = try? Data(contentsOf: file),
                        let image = try? JSONDecoder().decode(PreparedImage.self, from: data)
                    else { return nil }
                    let date = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate
                    return (date ?? .distantPast, image)
                }
                return dated.sorted { $0.0 < $1.0 }.map(\.1)
            },
            save: { image, profileID in
                try? FileManager.default.createDirectory(at: folder(for: profileID), withIntermediateDirectories: true)
                guard let data = try? JSONEncoder().encode(image) else { return }
                try? data.write(to: url(for: image.id, profileID: profileID), options: .atomic)
            },
            remove: { imageID, profileID in
                try? FileManager.default.removeItem(at: url(for: imageID, profileID: profileID))
            },
            removeAll: { profileID in
                try? FileManager.default.removeItem(at: folder(for: profileID))
            },
            profileIDs: {
                let folders = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
                return folders.compactMap(UUID.init(uuidString:))
            }
        )
    }
}

extension PreparedImageStore: DependencyKey {
    public static var liveValue: Self {
        .files(in: URL.cachesDirectory.appendingPathComponent("PreparedImages", isDirectory: true))
    }

    public static var testValue: Self { .inMemory() }
    public static var previewValue: Self { .inMemory() }
}

extension DependencyValues {
    public var preparedImageStore: PreparedImageStore {
        get { self[PreparedImageStore.self] }
        set { self[PreparedImageStore.self] = newValue }
    }
}

// MARK: - Preparer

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
/// main actor.
@MainActor
public final class GeneratedImagePreparer {
    /// The longest time that one generation can take. A longer generation is cancelled.
    public static let generationTimeout: Duration = .seconds(120)
    /// The most images in the cache for one profile, in use or not. No preparation starts
    /// when the cache has this many.
    public static let maximumCachedImages = 3

    private var preparations: [UUID: Task<PreparedImage?, Never>] = [:]
    /// The images that brushes use now, for each profile.
    private var imagesInUse: [UUID: Set<UUID>] = [:]

    @Dependency(\.preparedImageStore) private var store
    @Dependency(\.continuousClock) private var clock
    @Dependency(\.withRandomNumberGenerator) private var withRandomNumberGenerator

    public init() {}

    /// Gives the oldest cached image that has the current style and that no brush uses to a
    /// brush, and marks it as in use. Returns nil when there is none.
    public func takeImage(for profile: Profile) async -> PreparedImage? {
        let images = await loadImages(for: profile.id)
        guard let image = images.first(where: {
            $0.style == profile.generatedImageStyle && !imagesInUse[profile.id, default: []].contains($0.id)
        }) else { return nil }
        imagesInUse[profile.id, default: []].insert(image.id)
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

    /// True while a preparation runs for the profile.
    public func isPreparing(_ profileID: UUID) -> Bool {
        preparations[profileID] != nil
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
        let task = Task { [store, clock] () -> PreparedImage? in
            defer { self.preparations[profile.id] = nil }
            guard await self.removeOldStyles(for: profile) < Self.maximumCachedImages else { return nil }
            _ = await photoService.requestAuthorization()
            guard
                let seedIdentifier = SeedPhotoSelection.photoIdentifier(
                    from: albumIdentifier, events: events, photoService: photoService
                ),
                let seed = await photoService.loadImageData(
                    for: seedIdentifier,
                    targetWidth: SeedPhotoSelection.seedSize,
                    targetHeight: SeedPhotoSelection.seedSize
                ),
                let data = await ImageGeneration.generate(
                    from: seed, style: drawnStyle, generator: imageGenerator,
                    clock: clock, timeout: Self.generationTimeout
                )
            else { return nil }
            let image = PreparedImage(
                imageData: data, seedPhotoIdentifier: seedIdentifier, style: profile.generatedImageStyle
            )
            await Task.detached { store.save(image, profile.id) }.value
            return image
        }
        preparations[profile.id] = task
        return task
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

// MARK: - Seed photo

enum SeedPhotoSelection {
    /// The width and height for which a photo loads. The photo keeps its aspect ratio.
    static let seedSize = 800.0

    /// A random album photo by the usual rules: prefer a photo the profile has never seen, and
    /// avoid recent photos. It is never a generated image that a brush saved.
    @MainActor
    static func photoIdentifier(
        from albumIdentifier: String,
        events: [BrushingEvent],
        photoService: any PhotoService
    ) -> String? {
        let recent = events
            .sorted(by: { $0.timestamp < $1.timestamp })
            .compactMap(\.photoLocalIdentifier)
        let viewed = Set(events.compactMap(\.photoLocalIdentifier))
        let generated = events.compactMap(\.generatedPhotoLocalIdentifier)
        return photoService.getRandomPhotoIdentifier(
            from: albumIdentifier,
            viewedIdentifiers: Array(viewed),
            recentlyUsedIdentifiers: recent,
            excludedIdentifiers: generated
        )
    }
}

// MARK: - Timeouts

@MainActor
enum ImageGeneration {
    /// Returns a generated image, or nil when the generation fails or times out. At the
    /// timeout the generation is cancelled.
    static func generate(
        from seed: Data,
        style: GeneratedImageStyle,
        generator: any ImageGenerator,
        clock: any Clock<Duration>,
        timeout: Duration
    ) async -> Data? {
        let generation = Task { try? await generator.generateImage(from: seed, style: style) }
        let result = await value(of: generation, timeout: timeout, clock: clock)
        if result == nil { generation.cancel() }
        return result
    }

    /// The value of `task`, or nil when the task takes longer than `timeout`. It does not
    /// cancel the task, so the task can still finish its work.
    static func value<Value: Sendable>(
        of task: Task<Value?, Never>,
        timeout: Duration,
        clock: any Clock<Duration>
    ) async -> Value? {
        await withCheckedContinuation { continuation in
            let resume = ResumeOnce(continuation)
            let timer = Task {
                guard (try? await clock.sleep(for: timeout)) != nil else { return }
                resume(nil)
            }
            Task {
                let value = await task.value
                timer.cancel()
                resume(value)
            }
        }
    }

    /// Resumes a continuation with the first value only.
    private final class ResumeOnce<Value: Sendable> {
        private var continuation: CheckedContinuation<Value?, Never>?

        init(_ continuation: CheckedContinuation<Value?, Never>) {
            self.continuation = continuation
        }

        func callAsFunction(_ value: Value?) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }
}
