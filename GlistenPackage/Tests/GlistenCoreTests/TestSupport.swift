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

extension Date {
    /// `testNow` on the given day offset, at the given time of day in `testCalendar`.
    static func testDay(_ dayOffset: Int, hour: Int = 12, minute: Int = 0) -> Date {
        let day = testCalendar.date(byAdding: .day, value: dayOffset, to: testNow)!
        return testCalendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }
}

/// A deterministic random number generator (SplitMix64) for dependency injection.
struct FakeRandomNumberGenerator: RandomNumberGenerator, Sendable {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// A simple seeded RNG (xorshift64) for deterministic tests.
struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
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
