//
//  GenerationLog.swift
//  Glisten
//

import Dependencies
import Foundation

/// One event of generated images: a generation, or a brush that looked in the cache.
/// The debug section of the profile edit screen shows the log.
public struct GenerationLogEntry: Codable, Equatable, Sendable, Identifiable {
    public enum Outcome: String, Codable, Sendable {
        /// A preparation made and stored an image.
        case generated
        /// A generation failed or timed out.
        case failed
        /// A preparation stopped before the generation, for example because the cache is full.
        case skipped
        /// A brush took a cached image.
        case used
        /// A brush found no cached image that it could use.
        case missed
    }

    public var id: UUID
    public var profileID: UUID
    public var date: Date
    public var outcome: Outcome
    public var detail: String
    /// The time from the start of the preparation, for a generation.
    public var duration: TimeInterval?

    public init(
        id: UUID = UUID(),
        profileID: UUID,
        date: Date,
        outcome: Outcome,
        detail: String,
        duration: TimeInterval? = nil
    ) {
        self.id = id
        self.profileID = profileID
        self.date = date
        self.outcome = outcome
        self.detail = detail
        self.duration = duration
    }
}

/// The newest log entries, oldest first. It is kept across launches in `keyValueStore`.
struct GenerationLog {
    static let key = "generatedImages.log"
    /// The most entries that the log keeps, for all profiles.
    static let maximumEntries = 50

    @Dependency(\.keyValueStore) private var keyValueStore

    func load() -> [GenerationLogEntry] {
        guard let data = keyValueStore.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([GenerationLogEntry].self, from: data)) ?? []
    }

    func save(_ entries: [GenerationLogEntry]) {
        keyValueStore.set(try? JSONEncoder().encode(Array(entries.suffix(Self.maximumEntries))), forKey: Self.key)
    }
}
