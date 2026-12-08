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
    @concurrent
    func entries() async throws -> [AppLogEntry] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let predicate = NSPredicate(format: "subsystem == %@", GlistenLog.subsystem)
        return try store.getEntries(matching: predicate).compactMap { entry in
            guard let log = entry as? OSLogEntryLog else { return nil }
            return AppLogEntry(
                date: log.date,
                level: Self.level(of: log.level),
                category: log.category,
                message: log.composedMessage
            )
        }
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
