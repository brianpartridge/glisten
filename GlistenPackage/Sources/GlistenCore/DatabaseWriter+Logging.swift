//
//  DatabaseWriter+Logging.swift
//  Glisten
//

import SQLiteData

extension DatabaseWriter {
    /// Runs `updates` in one write transaction. On an error, it logs `message` in the `database`
    /// category and returns nil, so the caller gives the safe result. See "Errors: log or report"
    /// in AGENTS.md.
    @discardableResult
    public func write<T>(
        logging log: GlistenLog,
        _ message: String,
        _ updates: (Database) throws -> T
    ) -> T? {
        log.withErrorLogging(.database, message) {
            try write(updates)
        }
    }
}
