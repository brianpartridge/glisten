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

    @Test func nextValueReturnsTheFirstValue() async throws {
        let (stream, continuation) = AsyncStream.makeStream(of: Int.self)
        continuation.yield(7)
        #expect(try await nextValue(of: stream) == 7)
    }

    @Test func nextValueThrowsAtTheTimeout() async {
        let (stream, continuation) = AsyncStream.makeStream(of: Int.self)
        await #expect(throws: WaitTimeoutError.self) {
            try await nextValue(of: stream, timeout: .milliseconds(50))
        }
        withExtendedLifetime(continuation) {}
    }
}
