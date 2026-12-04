//
//  TestTime.swift
//  GlistenTestSupport
//
//  The fixed time values that both test targets use. No test reads the wall clock, the
//  current calendar, or the local time zone. Use `testNow` and `testCalendar`, or
//  `Calendar.fixed(_:)`. Foundation only, so this target builds on Linux.
//

import Foundation

extension Calendar {
    /// A Gregorian calendar in a fixed time zone, so a test does not depend on the Mac's settings.
    public static func fixed(_ timeZoneIdentifier: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        guard let timeZone = TimeZone(identifier: timeZoneIdentifier) else {
            preconditionFailure("Unknown time zone identifier \(timeZoneIdentifier)")
        }
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }
}

/// The fixed "now" for tests: 2026-11-10 10:40:00 UTC. It is a whole number of seconds, so date
/// math is exact. It is late enough in the day that "now minus a few hours" is still today.
public let testNow = Date(timeIntervalSinceReferenceDate: 816_000_000)

/// The fixed calendar for tests: Gregorian in UTC.
public let testCalendar = Calendar.fixed()

/// A fixed birthday for tests that do not test birthdays: 2020-01-06 UTC.
/// It is not on the day of `testNow`, so no birthday message shows.
public let testBirthday = Date(timeIntervalSinceReferenceDate: 600_000_000)

extension Date {
    /// `testNow` on the given day offset, at the given time of day in `testCalendar`.
    public static func testDay(_ dayOffset: Int, hour: Int = 12, minute: Int = 0) -> Date {
        guard
            let day = testCalendar.date(byAdding: .day, value: dayOffset, to: testNow),
            let date = testCalendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        else {
            preconditionFailure("testCalendar cannot make day \(dayOffset) at \(hour):\(minute)")
        }
        return date
    }
}
