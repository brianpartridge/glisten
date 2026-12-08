//
//  RealAppLogStore.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import GlistenCore
import OSLog

/// Reads the log lines of this process from `OSLogStore`, filtered to the app subsystem.
/// The store holds only the lines since this launch. A private value reads as `<private>`, as
/// in the system log.
nonisolated struct RealAppLogStore: AppLogStore {
    /// The store gives the lines oldest first. The tail keeps only the newest `limit` while it
    /// reads, so the memory does not grow with the length of the session.
    @concurrent
    func entries(limit: Int) async throws -> AppLogTail {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let predicate = NSPredicate(format: "subsystem == %@", GlistenLog.subsystem)
        var tail = AppLogTail(limit: limit)
        for entry in try store.getEntries(matching: predicate) {
            guard let log = entry as? OSLogEntryLog else { continue }
            tail.append(AppLogEntry(
                date: log.date,
                level: Self.level(of: log.level),
                category: log.category,
                message: log.composedMessage
            ))
        }
        return tail
    }

    /// `.undefined` is the level of `Logger.log`, which writes at the default level, so it reads
    /// as a notice.
    private static func level(of level: OSLogEntryLog.Level) -> AppLogEntry.Level {
        switch level {
        case .debug: .debug
        case .info: .info
        case .notice, .undefined: .notice
        case .error: .error
        case .fault: .fault
        @unknown default: .notice
        }
    }
}
#endif
