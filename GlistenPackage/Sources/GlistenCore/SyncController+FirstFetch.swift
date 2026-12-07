//
//  SyncController+FirstFetch.swift
//  Glisten
//

import Dependencies
import Foundation

extension SyncController {
    /// The time limit of `waitForFirstFetchEnd` in the app. The photo identifier backfill then
    /// runs also when no fetch ends, for example with no iCloud account.
    public static let firstFetchTimeLimit: Duration = .seconds(60)

    /// Returns when the first fetch of this launch ended, when sync does not run, or after
    /// `timeout` on `@Dependency(\.continuousClock)`. The photo identifier backfill waits on it,
    /// so rows from other devices are in the database before it runs (issue #96, phase 4). A
    /// send alone does not end the wait, because it brings no rows from other devices.
    public func waitForFirstFetchEnd(timeout: Duration) async {
        @Dependency(\.continuousClock) var clock
        await waitForCondition(timeout: timeout, clock: clock) { [weak self] in
            guard let self else { return true }
            return !self.isRunning || self.lastFetchEnded != nil
        }
    }
}

/// Returns when `condition` is true, or after `timeout` on `clock`. It waits on `Observations`,
/// so `condition` must read only observable state. A cancel of the caller also ends the wait.
func waitForCondition(
    timeout: Duration,
    clock: any Clock<Duration>,
    _ condition: @escaping @MainActor @Sendable () -> Bool
) async {
    await withTaskGroup(of: Void.self) { group in
        group.addTask { await waitForObservation(condition) }
        group.addTask { try? await clock.sleep(for: timeout) }
        await group.next()
        group.cancelAll()
    }
}

/// Returns when `condition` is true, or when the task is cancelled.
@MainActor
private func waitForObservation(_ condition: @escaping @MainActor @Sendable () -> Bool) async {
    guard !condition() else { return }
    for await isMet in Observations(condition) where isMet {
        return
    }
}
