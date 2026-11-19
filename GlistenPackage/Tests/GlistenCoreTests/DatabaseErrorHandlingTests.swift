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

/// The database has no tables, so each read fails.
@MainActor
@Suite(.dependencies { $0.defaultDatabase = try DatabaseQueue() })
struct ProfileManagerReadFailureTests {
    /// The initial profile load fails too. That is a known issue here.
    private func makeManager() -> ProfileManager {
        var manager: ProfileManager?
        withKnownIssue {
            manager = ProfileManager()
        }
        return manager ?? ProfileManager()
    }

    @Test
    func loadProfilesReportsAnIssueAndKeepsProfilesEmpty() {
        var manager: ProfileManager?
        withKnownIssue {
            manager = ProfileManager()
        } matching: { issue in
            issue.description.contains("no such table: profiles")
        }
        #expect(manager?.profiles == [])
    }

    @Test
    func eventsReportsAnIssueAndReturnsEmpty() {
        let manager = makeManager()
        var events: [BrushingEvent]?
        withKnownIssue {
            events = manager.events(for: UUID())
        } matching: { issue in
            issue.description.contains("no such table: brushingEvents")
        }
        #expect(events == [])
    }

    @Test
    func allEventsReportsAnIssueAndReturnsEmpty() {
        let manager = makeManager()
        var events: [BrushingEvent]?
        withKnownIssue {
            events = manager.allEvents()
        } matching: { issue in
            issue.description.contains("no such table: brushingEvents")
        }
        #expect(events == [])
    }

    @Test
    func ledgerEntriesReportsAnIssueAndReturnsEmpty() {
        let manager = makeManager()
        var entries: [TokenLedgerEntry]?
        withKnownIssue {
            entries = manager.ledgerEntries(for: UUID())
        } matching: { issue in
            issue.description.contains("no such table: tokenLedgerEntries")
        }
        #expect(entries == [])
    }

    @Test
    func tokenBalanceReportsAnIssueAndReturnsZero() {
        let manager = makeManager()
        var balance: Int?
        withKnownIssue {
            balance = manager.tokenBalance(for: UUID())
        } matching: { issue in
            issue.description.contains("no such table: tokenLedgerEntries")
        }
        #expect(balance == 0)
    }
}
