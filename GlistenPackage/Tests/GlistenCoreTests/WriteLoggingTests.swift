//
//  WriteLoggingTests.swift
//  GlistenCoreTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    try $0.bootstrapDatabase()
})
struct WriteLoggingTests {
    @Test func writeLoggingReturnsTheValueAndLogsNothingOnSuccess() {
        let recorder = LogRecorder()

        let count = currentDatabase.write(logging: recorder.log, "The test write failed.") { db in
            try ProfileWrites.insert(Profile.Draft(name: "Ada", birthday: testBirthday), in: db)
            return try Profile.fetchCount(db)
        }

        #expect(count == 1)
        #expect(recorder.entries.isEmpty)
    }

    @Test func writeLoggingLogsTheErrorRollsBackAndReturnsNil() throws {
        let recorder = LogRecorder()

        let result: Void? = currentDatabase.write(logging: recorder.log, "The test write failed.") { db in
            try ProfileWrites.insert(Profile.Draft(name: "Ada", birthday: testBirthday), in: db)
            try EventWrites.insert(BrushingEvent.Draft(profileID: UUID(-2), timestamp: testNow), in: db)
        }

        #expect(result == nil)
        let entry = try #require(recorder.entries.only)
        #expect(entry.message == "The test write failed.")
        #expect(entry.category == .database)
        #expect(try currentDatabase.read { db in try Profile.fetchCount(db) } == 0)
    }
}
