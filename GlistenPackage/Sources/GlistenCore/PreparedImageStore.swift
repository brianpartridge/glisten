//
//  PreparedImageStore.swift
//  Glisten
//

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
