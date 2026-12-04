//
//  QueryTrace.swift
//  Glisten
//

import Dependencies
import Foundation
import os
import SQLiteData

extension Configuration {
    /// Traces each SQL statement in a DEBUG build, as the SQLiteData skill recommends.
    ///
    /// The live app writes to the "SQL" category of the unified log. A preview prints to the
    /// console. A test traces nothing. A Release build traces nothing, so no data leaks to the
    /// log and no time is lost.
    ///
    /// The trace skips the statements of the sync engine and of its triggers. Trigger
    /// statements start with `--`.
    mutating func traceQueriesInDebug(context: DependencyContext) {
        #if DEBUG
        guard context != .test else { return }
        prepareDatabase { db in
            db.trace(options: .profile) { event in
                guard !SyncEngine.isSynchronizing else { return }
                let sql = event.expandedDescription
                guard !sql.hasPrefix("--") else { return }
                switch context {
                case .live:
                    queryLogger.debug("\(sql)")
                case .preview:
                    print(sql)
                case .test:
                    break
                }
            }
        }
        #endif
    }
}

#if DEBUG
private let queryLogger = Logger(subsystem: "net.brianpartridge.Glisten", category: "SQL")
#endif
