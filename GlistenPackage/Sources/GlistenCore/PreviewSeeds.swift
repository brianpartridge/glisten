//
//  PreviewSeeds.swift
//  GlistenCore
//

#if DEBUG
import Dependencies
import Foundation
import SQLiteData

/// The seed data of the SwiftUI previews (issue #137).
///
/// The app target does not import SQLiteData, so a preview cannot call `db.seed { }` itself.
/// Each function opens the in-memory preview database, seeds one scenario with `db.seed { }`,
/// and returns what the preview needs. A row that another row or the preview needs has a
/// fixed `UUID(n)`. Other rows are drafts and get their id from the `uuid()` default.
///
/// The data previews use a fixed clock: `@Dependency(\.date)` starts at `now` and moves
/// forward at the real rate, and `@Dependency(\.calendar)` is `calendar`. So a preview looks
/// the same on each day, and a brush that starts from a preview still ends. The brushing
/// previews keep the live clock.
///
/// A failure throws. A preview calls each function with `try!`, because a preview without its
/// data has no use.
public enum PreviewSeeds {
    /// The fixed "now" of the data previews: Tuesday, 10 November 2026, 19:00 UTC.
    public static let now = Date(timeIntervalSinceReferenceDate: 816_030_000)

    /// The calendar of the data previews, in UTC.
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// A birthday that is not on the day of `now`, so no birthday message shows.
    static let birthday = Date(timeIntervalSinceReferenceDate: 620_000_000)

    // MARK: - Scenarios with the fixed clock

    /// Emma with three brushes in the last two hours. For the profile detail preview.
    @MainActor
    @discardableResult
    public static func emmaWithRecentBrushes() throws -> Profile.ID {
        try seedWithFixedClock {
            Profile(id: UUID(1), name: "Emma", birthday: birthday)
            for hours in [0, 1, 2] {
                BrushingEvent.Draft(profileID: UUID(1), timestamp: hoursBeforeNow(hours))
            }
        }
        return UUID(1)
    }

    /// Emma with brushes from today back to two months ago. For the history preview.
    @MainActor
    @discardableResult
    public static func emmaWithHistory() throws -> Profile.ID {
        try seedWithFixedClock {
            Profile(id: UUID(1), name: "Emma", birthday: birthday)
            for hours in [0, 1, 24, 24 * 7, 24 * 30, 24 * 60] {
                BrushingEvent.Draft(profileID: UUID(1), timestamp: hoursBeforeNow(hours))
            }
        }
        return UUID(1)
    }

    /// Emma in pink with no brushes and no tokens. For the Rewards Shop preview.
    @MainActor
    @discardableResult
    public static func emmaInPink() throws -> Profile.ID {
        try seedWithFixedClock {
            Profile(id: UUID(1), name: "Emma", birthday: birthday, tintColor: .pink)
        }
        return UUID(1)
    }

    /// Ada with no brushes. For the debug menu preview.
    @MainActor
    public static func ada() throws {
        try seedWithFixedClock {
            Profile(id: UUID(2), name: "Ada", birthday: birthday)
        }
    }

    /// Emma and Ada, each with some brushes. For the profile list preview.
    @MainActor
    public static func emmaAndAda() throws {
        try seedWithFixedClock {
            Profile(id: UUID(1), name: "Emma", birthday: birthday)
            Profile(id: UUID(2), name: "Ada", birthday: birthday, tintColor: .pink)
            for hours in [1, 12, 24, 36] {
                BrushingEvent.Draft(profileID: UUID(1), timestamp: hoursBeforeNow(hours))
            }
            BrushingEvent.Draft(profileID: UUID(2), timestamp: hoursBeforeNow(2))
        }
    }

    // MARK: - Scenarios with the live clock

    /// Emma with no brushes, for the brushing previews, and returns the stored profile. The
    /// brushing view model takes the profile, and a completed brush saves its event for it.
    @MainActor
    public static func emmaForBrushing(tintColor: ProfileColor = .blue) throws -> Profile {
        try prepareDependencies {
            try $0.bootstrapDatabase()
        }
        return try seed {
            Profile(id: UUID(1), name: "Emma", birthday: birthday, tintColor: tintColor)
        } returning: { db in
            try Profile.find(UUID(1)).fetchOne(db)
        }
    }

    // MARK: - Helpers

    /// A date generator that starts at `start` and moves forward at the real rate. A constant
    /// date would stop the brush timer of a brush that starts from a preview, because the
    /// brush reads its elapsed time from `@Dependency(\.date)`.
    static func advancingDate(from start: Date) -> DateGenerator {
        let clock = ContinuousClock()
        let origin = clock.now
        return DateGenerator {
            start.addingTimeInterval(origin.duration(to: clock.now) / .seconds(1))
        }
    }

    private static func hoursBeforeNow(_ hours: Int) -> Date {
        now.addingTimeInterval(-3_600 * Double(hours))
    }

    /// Opens the preview database with `now` and `calendar` in the dependencies, then seeds it.
    @MainActor
    private static func seedWithFixedClock(
        @SeedsBuilder _ rows: () -> [any Table]
    ) throws {
        try prepareDependencies {
            $0.date = advancingDate(from: now)
            $0.calendar = calendar
            try $0.bootstrapDatabase()
        }
        _ = try seed(rows) { _ in () }
    }

    private static func seed<Value>(
        @SeedsBuilder _ rows: () -> [any Table],
        returning value: (Database) throws -> Value?
    ) throws -> Value {
        @Dependency(\.defaultDatabase) var database
        return try database.write { db in
            try db.seed(rows)
            guard let result = try value(db) else {
                throw MissingSeedRowError()
            }
            return result
        }
    }
}

/// A seeded row is not in the preview database after the seed.
struct MissingSeedRowError: Error {}
#endif
