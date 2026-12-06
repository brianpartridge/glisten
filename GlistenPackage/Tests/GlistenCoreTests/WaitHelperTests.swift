//
//  WaitHelperTests.swift
//  GlistenCoreTests
//
//  The shared waits in TestSupport.swift end at their timeout, so a test that waits for a
//  signal that never comes fails in a short time.
//

import Foundation
import Observation
import Testing
@testable import GlistenCore

@MainActor @Observable
private final class Flag {
    var isSet = false
}

/// A plain value, not observable, so a change never wakes `Observations`. Only the last check
/// after the deadline can see it.
@MainActor
private final class PlainFlag {
    var isSet = false
}

@MainActor
struct WaitHelperTests {
    @Test func waitUntilReturnsWhenTheConditionBecomesTrue() async throws {
        let flag = Flag()
        Task { flag.isSet = true }
        try await waitUntil { flag.isSet }
        #expect(flag.isSet)
    }

    @Test func waitUntilThrowsAtTheTimeout() async {
        let flag = Flag()
        await #expect(throws: WaitTimeoutError.self) {
            try await waitUntil(timeout: .milliseconds(50)) { flag.isSet }
        }
    }

    /// A change that `Observations` did not deliver by the deadline still passes. On a busy main
    /// actor, the job that delivers a change can wait in the queue past the deadline.
    @Test func waitUntilChecksTheConditionOneMoreTimeAtTheDeadline() async throws {
        let flag = PlainFlag()
        // The deadline sets the flag only after `Observations` reads it as false. So the first
        // value is false, and only the last check can see the change.
        let checked = AsyncStream.makeStream(of: Void.self)
        try await waitUntil(
            timeout: .seconds(2),
            deadline: {
                // A bounded wait. With no first read, the deadline ends with the flag false, and
                // the test fails at once.
                guard (try? await nextValue(of: checked.stream)) != nil else { return }
                await MainActor.run { flag.isSet = true }
            },
            {
                checked.continuation.yield()
                return flag.isSet
            }
        )
        #expect(flag.isSet)
    }

    @Test func nextValueReturnsTheFirstValue() async throws {
        let (stream, continuation) = AsyncStream.makeStream(of: Int.self)
        continuation.yield(7)
        #expect(try await nextValue(of: stream) == 7)
    }

    /// A value that comes just before the deadline still passes. On a busy main actor, the job
    /// that takes the value can wait in the queue past the deadline.
    @Test func nextValueTakesAValueThatComesJustBeforeTheDeadline() async throws {
        let (stream, continuation) = AsyncStream.makeStream(of: Int.self)
        // The deadline sends the value and ends at once, off the main actor. The wait takes the
        // value on the main actor, so only the pass through the main actor queue at the deadline
        // lets it win.
        let value = try await nextValue(
            of: stream,
            timeout: .seconds(2),
            deadline: { continuation.yield(7) }
        )
        #expect(value == 7)
    }

    @Test func nextValueThrowsAtTheTimeout() async {
        let (stream, continuation) = AsyncStream.makeStream(of: Int.self)
        await #expect(throws: WaitTimeoutError.self) {
            try await nextValue(of: stream, timeout: .milliseconds(50))
        }
        withExtendedLifetime(continuation) {}
    }
}
