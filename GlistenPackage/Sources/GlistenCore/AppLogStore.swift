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

/// Reads the log lines of the app subsystem since this launch. `RealAppLogStore` in the app
/// target reads `OSLogStore`. Tests use `FakeAppLogStore`.
public protocol AppLogStore: Sendable {
    /// The lines of the subsystem `GlistenLog.subsystem`, in any order.
    func entries() async throws -> [AppLogEntry]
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

    public func entries() async throws -> [AppLogEntry] {
        let result = state.withLock { state in
            state.readCount += 1
            return state.result
        }
        return try result.get()
    }
}
#endif
