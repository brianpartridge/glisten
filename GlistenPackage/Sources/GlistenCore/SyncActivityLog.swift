//
//  SyncActivityLog.swift
//  Glisten
//

import Foundation

/// The fetch and send state of the sync engine, and the log lines for a change of it.
/// `SyncController` logs them in the `sync` category in every build. SQLiteData logs its own
/// events only in a Debug build, so a TestFlight build has only these lines.
struct SyncActivity: Equatable, Sendable {
    var isFetching = false
    var isSending = false

    /// The notices for a change from `old` to `new`, in a fixed order: fetch, then send.
    static func notices(from old: Self, to new: Self) -> [String] {
        var notices: [String] = []
        if old.isFetching != new.isFetching {
            notices.append(new.isFetching ? "Sync fetch started." : "Sync fetch ended.")
        }
        if old.isSending != new.isSending {
            notices.append(new.isSending ? "Sync send started." : "Sync send ended.")
        }
        return notices
    }
}
