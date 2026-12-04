//
//  DatabaseErrorHandlingTests.swift
//  GlistenCoreTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

// MARK: - Bootstrap

@Suite
struct BootstrapFailureTests {
    /// A database where the first migration fails part way. Its first statement creates
    /// `profiles`, then its second statement fails, because `brushingEvents` already exists.
    private func makeBrokenDatabase() throws -> DatabaseQueue {
        let database = try DatabaseQueue()
        try database.write { db in
            try db.execute(sql: #"CREATE TABLE "brushingEvents" ("id" TEXT PRIMARY KEY NOT NULL)"#)
        }
        return database
    }

    @Test
    func failingMigrationThrowsToTheCaller() throws {
        let broken = try makeBrokenDatabase()
        var dependencies = DependencyValues()
        dependencies.context = .test

        #expect(throws: DatabaseError.self) {
            try dependencies.bootstrapDatabase(broken)
        }
    }

    @Test
    func failingMigrationDoesNotSetTheDatabase() throws {
        let original = try DatabaseQueue()
        let broken = try makeBrokenDatabase()
        var dependencies = DependencyValues()
        dependencies.context = .test
        dependencies.defaultDatabase = original

        #expect(throws: DatabaseError.self) {
            try dependencies.bootstrapDatabase(broken)
        }

        #expect(dependencies.defaultDatabase as AnyObject === original)
        #expect(dependencies.defaultDatabase as AnyObject !== broken)
    }

    @Test
    func failingMigrationIsRolledBack() throws {
        let broken = try makeBrokenDatabase()
        var dependencies = DependencyValues()
        dependencies.context = .test

        #expect(throws: DatabaseError.self) {
            try dependencies.bootstrapDatabase(broken)
        }

        // The migration created `profiles` before it failed. The rollback removed it, and no
        // migration is recorded as applied. GRDB creates its empty bookkeeping table before
        // the first migration runs.
        let (tables, appliedMigrations) = try broken.read { db in
            (
                try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name"),
                try Int.fetchOne(db, sql: "SELECT count(*) FROM grdb_migrations") ?? -1
            )
        }
        #expect(tables == ["brushingEvents", "grdb_migrations"])
        #expect(appliedMigrations == 0)
    }

    @Test
    func successfulBootstrapSetsTheDatabase() throws {
        let original = try DatabaseQueue()
        let fresh = try DatabaseQueue()
        var dependencies = DependencyValues()
        dependencies.context = .test
        dependencies.defaultDatabase = original

        try dependencies.bootstrapDatabase(fresh)

        #expect(dependencies.defaultDatabase as AnyObject === fresh)
    }
}

// MARK: - Read errors

/// The database has no tables, so each read fails. Each read logs the error and gives a safe
/// result.
@MainActor
@Suite(.dependencies { $0.defaultDatabase = try DatabaseQueue() })
struct ProfileManagerReadFailureTests {
    let recorder = LogRecorder()

    /// The initial profile load fails too, and logs one entry.
    private func makeManager() -> ProfileManager {
        withDependencies {
            $0.glistenLog = recorder.log
        } operation: {
            ProfileManager()
        }
    }

    /// The entries after the initial load.
    private func entriesAfterLoad() -> ArraySlice<GlistenLog.Entry> {
        recorder.entries.dropFirst()
    }

    @Test
    func loadProfilesLogsAnErrorAndKeepsProfilesEmpty() throws {
        let manager = makeManager()
        #expect(manager.profiles == [])
        let entry = try #require(recorder.entries.only)
        #expect(entry.category == .database)
        #expect(entry.message == "The profile load failed. The profile list does not change.")
        #expect(entry.errorType == "GRDB.DatabaseError")
        #expect(entry.privateDetail?.contains("no such table: profiles") == true)
    }

    @Test
    func eventsLogsAnErrorAndReturnsEmpty() throws {
        let manager = makeManager()
        #expect(manager.events(for: UUID(-1)) == [])
        let entry = try #require(entriesAfterLoad().only)
        #expect(entry.message == "The event read failed. Returns no events.")
        #expect(entry.privateDetail?.contains("no such table: brushingEvents") == true)
    }

    @Test
    func allEventsLogsAnErrorAndReturnsEmpty() throws {
        let manager = makeManager()
        #expect(manager.allEvents() == [])
        let entry = try #require(entriesAfterLoad().only)
        #expect(entry.message == "The read of all events failed. Returns no events.")
        #expect(entry.privateDetail?.contains("no such table: brushingEvents") == true)
    }

    @Test
    func ledgerEntriesLogsAnErrorAndReturnsEmpty() throws {
        let manager = makeManager()
        #expect(manager.ledgerEntries(for: UUID(-1)) == [])
        let entry = try #require(entriesAfterLoad().only)
        #expect(entry.message == "The ledger read failed. Returns no entries.")
        #expect(entry.privateDetail?.contains("no such table: tokenLedgerEntries") == true)
    }

    @Test
    func tokenBalanceLogsAnErrorAndReturnsZero() throws {
        let manager = makeManager()
        #expect(manager.tokenBalance(for: UUID(-1)) == 0)
        let entry = try #require(entriesAfterLoad().only)
        #expect(entry.message == "The ledger read failed. Returns no entries.")
    }
}

// MARK: - Log

@Suite
struct GlistenLogTests {
    struct Failure: Error, CustomStringConvertible {
        var description: String { "secret detail" }
    }

    @Test
    func withErrorLoggingReturnsTheValueAndLogsNothingOnSuccess() {
        let recorder = LogRecorder()
        #expect(recorder.log.withErrorLogging(.database, "Unused.") { 42 } == 42)
        #expect(recorder.entries.isEmpty)
    }

    @Test
    func withErrorLoggingLogsTheErrorAndReturnsNil() {
        let recorder = LogRecorder()
        let result: Int? = recorder.log.withErrorLogging(.backup, "The work failed.") { throw Failure() }
        #expect(result == nil)
        #expect(recorder.entries == [GlistenLog.Entry(
            category: .backup,
            message: "The work failed.",
            errorType: String(reflecting: Failure.self),
            privateDetail: "secret detail"
        )])
    }

    @Test
    func asyncWithErrorLoggingLogsTheErrorAndReturnsNil() async {
        let recorder = LogRecorder()
        let result: Int? = await recorder.log.withErrorLogging(.sync, "The work failed.") {
            await Task.yield()
            throw Failure()
        }
        #expect(result == nil)
        #expect(recorder.entries.map(\.category) == [.sync])
    }

    @Test
    func privateDetailFollowsTheErrorDescription() {
        let recorder = LogRecorder()
        recorder.log.error(.database, "Bad.", error: Failure(), privateDetail: "profile 1")
        recorder.log.error(.database, "Bad.", privateDetail: "profile 2")
        #expect(recorder.entries.map(\.privateDetail) == ["secret detail profile 1", "profile 2"])
        #expect(recorder.entries.map(\.errorType) == [String(reflecting: Failure.self), nil])
    }
}

extension Collection {
    /// The one element, or nil when the count is not 1.
    var only: Element? {
        count == 1 ? first : nil
    }
}
