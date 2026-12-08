//
//  GlistenLog.swift
//  Glisten
//

import Dependencies
import Foundation
import OSLog

/// The log for runtime errors: a failed read or write, a failed backup, a broken sync
/// metadatabase, or an engine that does not start. Each of these errors has a safe result or an
/// alert, so the app logs it and continues. It also logs a few notices that help to find a sync
/// problem, for example a received push. Use `reportIssue` only for a programmer error.
/// See "Errors: log or report" in AGENTS.md.
///
/// The live value writes to `os.Logger` at the `.error` level, with the subsystem
/// `net.brianpartridge.Glisten` and one category for each area. The test value drops each
/// entry. A test that checks a log sets a sink that records the entries, and does not read the
/// system log.
///
/// Do not put personal data in a message. A message is public in the log. The error
/// description is private, because it can hold SQL text or a file path. Give an ID with
/// `privateDetail`.
public struct GlistenLog: Sendable {
    /// The area of the app that had the error. It is the `os.Logger` category.
    public enum Category: String, Sendable, CaseIterable {
        case database
        case sync
        case backup
        /// A Photos call, for example a cloud identifier mapping.
        case photos
    }

    /// The `os.Logger` level of an entry.
    public enum Level: String, Sendable {
        /// A runtime error. See `error(_:_:error:privateDetail:)`.
        case error
        /// A fact for diagnosis, for example a received push. See `notice(_:_:privateDetail:)`.
        case notice
    }

    /// One logged error or notice.
    public struct Entry: Equatable, Sendable {
        public var level: Level
        public var category: Category
        /// A fixed text with no personal data. It is public in the log.
        public var message: String
        /// The type of the error, for example `DatabaseError`. It is public in the log.
        public var errorType: String?
        /// The description of the error and other details, such as an ID. It is private in
        /// the log.
        public var privateDetail: String?

        public init(
            level: Level = .error,
            category: Category,
            message: String,
            errorType: String? = nil,
            privateDetail: String? = nil
        ) {
            self.level = level
            self.category = category
            self.message = message
            self.errorType = errorType
            self.privateDetail = privateDetail
        }
    }

    public static let subsystem = "net.brianpartridge.Glisten"

    private let sink: @Sendable (Entry) -> Void

    public init(sink: @escaping @Sendable (Entry) -> Void) {
        self.sink = sink
    }

    /// Logs a runtime error.
    public func error(_ category: Category, _ message: String, error: (any Error)? = nil, privateDetail: String? = nil) {
        let details = [error.map { String(describing: $0) }, privateDetail].compactMap(\.self)
        sink(Entry(
            category: category,
            message: message,
            errorType: error.map { String(reflecting: type(of: $0)) },
            privateDetail: details.isEmpty ? nil : details.joined(separator: " ")
        ))
    }

    /// Logs a fact for diagnosis at the `.notice` level, for example a received push or the end
    /// of a sync fetch. It is not an error. Obey the same rules: a fixed message with no
    /// personal data, and an ID only in `privateDetail`.
    public func notice(_ category: Category, _ message: String, privateDetail: String? = nil) {
        sink(Entry(level: .notice, category: category, message: message, privateDetail: privateDetail))
    }

    /// Runs `operation`. When it throws, logs the error and returns nil, so the caller can give
    /// a safe result. It replaces `withErrorReporting` for runtime errors.
    @discardableResult
    public func withErrorLogging<R>(
        _ category: Category,
        _ message: String,
        operation: () throws -> R
    ) -> R? {
        do {
            return try operation()
        } catch {
            self.error(category, message, error: error)
            return nil
        }
    }

    /// The async form of `withErrorLogging(_:_:operation:)`.
    @discardableResult
    public func withErrorLogging<R>(
        _ category: Category,
        _ message: String,
        isolation: isolated (any Actor)? = #isolation,
        operation: () async throws -> R
    ) async -> R? {
        do {
            return try await operation()
        } catch {
            self.error(category, message, error: error)
            return nil
        }
    }
}

extension GlistenLog {
    /// Writes each entry to `os.Logger`: an error at the `.error` level, a notice at the
    /// `.notice` level.
    public static let live = GlistenLog { entry in
        let logger = Logger(subsystem: subsystem, category: entry.category.rawValue)
        switch entry.level {
        case .error:
            logger.error("""
                \(entry.message, privacy: .public) \
                [\(entry.errorType ?? "no error", privacy: .public)] \
                \(entry.privateDetail ?? "", privacy: .private)
                """)
        case .notice:
            logger.notice("""
                \(entry.message, privacy: .public) \
                \(entry.privateDetail ?? "", privacy: .private)
                """)
        }
    }
}

extension GlistenLog {
    /// Drops each entry. It is the test value.
    public static let none = GlistenLog { _ in }
}

extension GlistenLog: DependencyKey {
    public static var liveValue: GlistenLog { .live }
    /// Tests log nothing, so a test needs no override. A test that checks a log sets a
    /// recording sink.
    public static var testValue: GlistenLog { .none }
    /// Previews write to `os.Logger`, so the Xcode console shows a preview error.
    public static var previewValue: GlistenLog { .live }
}

extension DependencyValues {
    /// The runtime error log. See `GlistenLog`.
    public var glistenLog: GlistenLog {
        get { self[GlistenLog.self] }
        set { self[GlistenLog.self] = newValue }
    }
}
