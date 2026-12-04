//
//  TestSupport.swift
//  GlistenTests
//
//  Shared fixed time values and fakes. No test reads the wall clock, the current calendar,
//  or the local time zone. Use `testNow` and `testCalendar`, or `Calendar.fixed(_:)`.
//

import Clocks
import ConcurrencyExtras
import Foundation
import Synchronization
@testable import GlistenCore

extension Calendar {
    /// A Gregorian calendar in a fixed time zone, so a test does not depend on the Mac's settings.
    static func fixed(_ timeZoneIdentifier: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }
}

/// The fixed "now" for tests: 2026-11-10 10:40:00 UTC. It is a whole number of seconds, so date
/// math is exact. It is late enough in the day that "now minus a few hours" is still today.
let testNow = Date(timeIntervalSinceReferenceDate: 816_000_000)

/// The fixed calendar for tests: Gregorian in UTC.
let testCalendar = Calendar.fixed()

/// A fixed birthday for tests that do not test birthdays: 2020-01-06 UTC.
/// It is not on the day of `testNow`, so no birthday message shows.
let testBirthday = Date(timeIntervalSinceReferenceDate: 600_000_000)

extension Date {
    /// `testNow` on the given day offset, at the given time of day in `testCalendar`.
    static func testDay(_ dayOffset: Int, hour: Int = 12, minute: Int = 0) -> Date {
        let day = testCalendar.date(byAdding: .day, value: dayOffset, to: testNow)!
        return testCalendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }
}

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

/// Records the runtime errors that a test logs, so a test does not read the system log.
/// Create the object under test inside `withDependencies { $0.glistenLog = recorder.log }`,
/// because a view model or a manager captures the log at init.
final class LogRecorder: Sendable {
    private let recorded = LockIsolated<[GlistenLog.Entry]>([])

    var entries: [GlistenLog.Entry] { recorded.value }

    var log: GlistenLog {
        GlistenLog { [recorded] entry in
            recorded.withValue { $0.append(entry) }
        }
    }
}

/// A refresh signal that the test controls. It counts the listeners and their ends.
final class ControlledRefreshSignal: Sendable {
    private struct State {
        var continuations: [AsyncStream<Void>.Continuation] = []
        var terminations = 0
    }

    private let state = Mutex(State())

    var listenerCount: Int {
        state.withLock { $0.continuations.count }
    }

    var terminationCount: Int {
        state.withLock { $0.terminations }
    }

    var dependency: RefreshSignal {
        RefreshSignal { [self] in
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
            continuation.onTermination = { [self] _ in
                state.withLock { $0.terminations += 1 }
            }
            state.withLock { $0.continuations.append(continuation) }
            return stream
        }
    }

    func send() {
        for continuation in state.withLock({ $0.continuations }) {
            continuation.yield()
        }
    }
}
