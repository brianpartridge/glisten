//
//  BrushingTimeline.swift
//  Glisten
//

import Foundation

/// The elapsed-time model of one brush session.
///
/// The timeline never reads a clock. Each mutation and query takes the current date as a
/// parameter, so a view can ask for `progress(at:)` at any frame date and tests can use fixed
/// dates. Elapsed time is clamped to `0...duration`.
public struct BrushingTimeline: Equatable, Sendable {
    /// The full brush length in seconds.
    public let duration: TimeInterval

    /// Time accumulated by running segments that have ended (by a pause).
    public private(set) var accumulatedElapsed: TimeInterval = 0

    /// The start date of the running segment. `nil` before the start and while paused.
    public private(set) var runningSince: Date?

    /// `true` after `start(at:)`.
    public private(set) var isStarted = false

    /// `true` after `pause(at:)` and before `resume(at:)`.
    public private(set) var isPaused = false

    public init(duration: TimeInterval) {
        self.duration = duration
    }

    /// Starts the timeline from zero. Calling it again restarts the timeline.
    public mutating func start(at date: Date) {
        accumulatedElapsed = 0
        runningSince = date
        isStarted = true
        isPaused = false
    }

    /// Freezes the elapsed time at its value for `date`. Has no effect when not running.
    public mutating func pause(at date: Date) {
        guard isStarted, !isPaused, let runningSince else { return }
        accumulatedElapsed += max(0, date.timeIntervalSince(runningSince))
        self.runningSince = nil
        isPaused = true
    }

    /// Continues from the elapsed time frozen by `pause(at:)`. Has no effect when not paused.
    public mutating func resume(at date: Date) {
        guard isStarted, isPaused else { return }
        runningSince = date
        isPaused = false
    }

    /// The elapsed brush time at `date`, clamped to `0...duration`.
    public func elapsed(at date: Date) -> TimeInterval {
        var elapsed = accumulatedElapsed
        if let runningSince {
            elapsed += max(0, date.timeIntervalSince(runningSince))
        }
        return min(max(0, elapsed), max(0, duration))
    }

    /// The brush progress at `date`, from 0 to 1.
    public func progress(at date: Date) -> Double {
        guard duration > 0 else { return isStarted ? 1 : 0 }
        return min(1, max(0, elapsed(at: date) / duration))
    }

    /// `true` when the elapsed time at `date` has reached the duration.
    public func isComplete(at date: Date) -> Bool {
        isStarted && elapsed(at: date) >= duration
    }
}
