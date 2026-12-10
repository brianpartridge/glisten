//
//  KeyValueStore.swift
//  Glisten
//

import Dependencies
import Foundation
import Synchronization

/// The small set of key-value reads and writes that the package needs.
///
/// Reach it with `@Dependency(\.keyValueStore)`. The live value is `RealKeyValueStore`.
/// Tests and previews get a fresh, empty `FakeKeyValueStore`, so they never touch real defaults.
///
/// A conformer must be safe to call from any thread, because a migration reads it on the
/// database queue. No requirement throws or reports a failure.
public protocol KeyValueStore: Sendable {
    /// The data stored for `key`, or `nil` when the key has no data value.
    func data(forKey key: String) -> Data?
    /// The integer stored for `key`, or 0 when the key has no integer value.
    func integer(forKey key: String) -> Int
    /// Stores `value` for `key`. A `nil` value removes the key.
    func set(_ value: Data?, forKey key: String)
    /// Stores `value` for `key`.
    func set(_ value: Int, forKey key: String)
    /// Removes the value of `key`. It does nothing when the key has no value.
    func removeValue(forKey key: String)
}

/// A `KeyValueStore` over `UserDefaults`.
public struct RealKeyValueStore: KeyValueStore {
    // UserDefaults is thread-safe, but the SDK does not mark it `Sendable`.
    nonisolated(unsafe) private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func data(forKey key: String) -> Data? {
        defaults.data(forKey: key)
    }

    public func integer(forKey key: String) -> Int {
        defaults.integer(forKey: key)
    }

    public func set(_ value: Data?, forKey key: String) {
        defaults.set(value, forKey: key)
    }

    public func set(_ value: Int, forKey key: String) {
        defaults.set(value, forKey: key)
    }

    public func removeValue(forKey key: String) {
        defaults.removeObject(forKey: key)
    }
}

/// An in-memory `KeyValueStore` for tests and previews.
public final class FakeKeyValueStore: KeyValueStore {
    private enum Value: Sendable {
        case data(Data)
        case integer(Int)
    }

    private let values = Mutex<[String: Value]>([:])

    public init(data: [String: Data] = [:], integers: [String: Int] = [:]) {
        for (key, value) in data { set(value, forKey: key) }
        for (key, value) in integers { set(value, forKey: key) }
    }

    /// The keys that hold a value, for test assertions.
    public var keys: Set<String> {
        values.withLock { Set($0.keys) }
    }

    public func data(forKey key: String) -> Data? {
        values.withLock {
            guard case let .data(data) = $0[key] else { return nil }
            return data
        }
    }

    public func integer(forKey key: String) -> Int {
        values.withLock {
            guard case let .integer(integer) = $0[key] else { return 0 }
            return integer
        }
    }

    public func set(_ value: Data?, forKey key: String) {
        values.withLock { $0[key] = value.map(Value.data) }
    }

    public func set(_ value: Int, forKey key: String) {
        values.withLock { $0[key] = .integer(value) }
    }

    public func removeValue(forKey key: String) {
        values.withLock { $0[key] = nil }
    }
}

// MARK: - Dependency registration

private enum KeyValueStoreKey: DependencyKey {
    static var liveValue: any KeyValueStore { RealKeyValueStore() }
    static var testValue: any KeyValueStore { FakeKeyValueStore() }
    static var previewValue: any KeyValueStore { FakeKeyValueStore() }
}

extension DependencyValues {
    public var keyValueStore: any KeyValueStore {
        get { self[KeyValueStoreKey.self] }
        set { self[KeyValueStoreKey.self] = newValue }
    }
}
