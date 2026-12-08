//
//  AppLogStore.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import Foundation
import Synchronization

/// One line of the app log, as the system log store gives it.
public struct AppLogEntry: Equatable, Sendable {
    /// The `os.Logger` level. The order is the order of importance.
    public enum Level: Int, Comparable, CaseIterable, Sendable {
        case debug
        case info
        case notice
        case error
        case fault

        public var title: String {
            switch self {
            case .debug: "Debug"
            case .info: "Info"
            case .notice: "Notice"
            case .error: "Error"
            case .fault: "Fault"
            }
        }

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var date: Date
    public var level: Level
    public var category: String
    /// The message with each private value as `<private>`, as the system log shows it.
    public var message: String

    public init(date: Date, level: Level, category: String, message: String) {
        self.date = date
        self.level = level
        self.category = category
        self.message = message
    }
}

/// The newest lines of a read, at most `limit`, and the count of older lines that it dropped.
/// A store appends each line as it reads, so it never holds more than `limit` lines.
public struct AppLogTail: Equatable, Sendable {
    public let limit: Int
    public private(set) var droppedCount = 0
    private var storage: [AppLogEntry] = []
    /// The place of the oldest kept line in `storage`, when `storage` is full.
    private var start = 0

    public init(limit: Int) {
        self.limit = max(0, limit)
        storage.reserveCapacity(self.limit)
    }

    /// Keeps the line. When the tail is full, the oldest kept line is dropped.
    public mutating func append(_ entry: AppLogEntry) {
        guard limit > 0 else {
            droppedCount += 1
            return
        }
        if storage.count < limit {
            storage.append(entry)
        } else {
            storage[start] = entry
            start = (start + 1) % limit
            droppedCount += 1
        }
    }

    /// The kept lines, in the order of `append`.
    public var entries: [AppLogEntry] {
        Array(storage[start...] + storage[..<start])
    }
}

/// Reads the log lines of the app subsystem since this launch. `RealAppLogStore` in the app
/// target reads `OSLogStore`. Tests use `FakeAppLogStore`.
public protocol AppLogStore: Sendable {
    /// The newest `limit` lines of the subsystem `GlistenLog.subsystem`, in store order, and the
    /// count of older lines. It keeps at most `limit` lines while it reads.
    func entries(limit: Int) async throws -> AppLogTail
}

/// Gives a fixed result, and counts the reads.
public final class FakeAppLogStore: AppLogStore {
    private struct State {
        var result: Result<[AppLogEntry], any Error>
        var readCount = 0
    }

    private let state: Mutex<State>

    public init(entries: [AppLogEntry] = []) {
        state = Mutex(State(result: .success(entries)))
    }

    public var readCount: Int { state.withLock { $0.readCount } }

    public func setResult(_ result: Result<[AppLogEntry], any Error>) {
        state.withLock { $0.result = result }
    }

    public func entries(limit: Int) async throws -> AppLogTail {
        let result = state.withLock { state in
            state.readCount += 1
            return state.result
        }
        var tail = AppLogTail(limit: limit)
        for entry in try result.get() {
            tail.append(entry)
        }
        return tail
    }
}
#endif
