//
//  TestSupport.swift
//  GlistenTests
//
//  Test helpers for the database and view model tests. The fixed time values (`testNow`,
//  `testCalendar`, `Calendar.fixed(_:)`) are in the GlistenTestSupport target, which this
//  file re-exports.
//

import Clocks
import ConcurrencyExtras
import Foundation
@testable import GlistenCore
@_exported import GlistenTestSupport

/// Drives the brush timer in tests. Moves the test clock and the date dependency together,
/// in 0.1 s steps, which is the interval of the brush timer. Starts at `testNow`.
final class BrushTime: Sendable {
    let clock = TestClock()
    private let elapsedMilliseconds = LockIsolated(0)

    var now: Date {
        testNow.addingTimeInterval(Double(elapsedMilliseconds.value) / 1_000)
    }

    func advance(seconds: Double) async {
        let steps = Int((seconds * 10).rounded())
        for _ in 0..<steps {
            elapsedMilliseconds.withValue { $0 += 100 }
            await clock.advance(by: .milliseconds(100))
        }
    }

    /// Moves only the date, with no clock tick. This is the gap between two timer ticks.
    func advanceDateOnly(seconds: Double) {
        elapsedMilliseconds.withValue { $0 += Int((seconds * 1_000).rounded()) }
    }
}

/// A new, empty folder in the temporary directory for one test. Call `remove()` in a `defer`.
/// Backup tests may write files only here.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "GlistenTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    deinit {
        remove()
    }
}

extension ProfileManager {
    /// Imports a JSON export. The safety backup goes into a temporary folder that is removed
    /// at once. Tests of the safety backup call the full method.
    func importProfiles(from data: Data) throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        try importProfiles(
            from: data,
            safetyBackupDirectory: directory.url,
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }
}
