//
//  QueriesTests.swift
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
struct QueriesTests {
    @Dependency(\.defaultDatabase) private var database

    private let adaID = UUID(-1)
    private let benID = UUID(-2)

    private func insertProfiles(_ ids: [UUID]) throws {
        try database.write { db in
            for (index, id) in ids.enumerated() {
                try Profile.insert {
                    Profile(id: id, name: "Kid \(index)", birthday: testBirthday)
                }
                .execute(db)
            }
        }
    }

    // MARK: - Profile.inListOrder

    @Test func profilesInListOrderUseTheRowOrder() throws {
        try insertProfiles([UUID(-3), adaID, benID])

        let profiles = try database.read { db in try Profile.inListOrder.fetchAll(db) }

        #expect(profiles.map(\.id) == [UUID(-3), adaID, benID])
        #expect(profiles == (try database.read { db in try Profile.fetchAll(db) }))
    }

    // MARK: - BrushingEvent.forProfile

    @Test func eventsForProfileAreThatProfileOnlyAndNewestFirst() throws {
        try insertProfiles([adaID, benID])
        let older = BrushingEvent(id: UUID(-10), profileID: adaID, timestamp: testNow.addingTimeInterval(-3_600))
        let newer = BrushingEvent(id: UUID(-11), profileID: adaID, timestamp: testNow)
        let other = BrushingEvent(id: UUID(-12), profileID: benID, timestamp: testNow)
        try database.write { db in
            for event in [older, other, newer] {
                try BrushingEvent.insert { event }.execute(db)
            }
        }

        let events = try database.read { db in try BrushingEvent.forProfile(adaID).fetchAll(db) }

        #expect(events.map(\.id) == [newer.id, older.id])
    }

    // MARK: - TokenLedgerEntry.forProfile

    @Test func ledgerEntriesForProfileAreThatProfileOnlyAndNewestFirst() throws {
        try insertProfiles([adaID, benID])
        let older = TokenLedgerEntry(
            id: UUID(-20), profileID: adaID, amount: 1, reason: .brushSession,
            timestamp: testNow.addingTimeInterval(-3_600)
        )
        let newer = TokenLedgerEntry(id: UUID(-21), profileID: adaID, amount: 2, reason: .dailyGoalBonus, timestamp: testNow)
        let other = TokenLedgerEntry(id: UUID(-22), profileID: benID, amount: 5, reason: .brushSession, timestamp: testNow)
        try database.write { db in
            for entry in [older, other, newer] {
                try TokenLedgerEntry.insert { entry }.execute(db)
            }
        }

        let entries = try database.read { db in try TokenLedgerEntry.forProfile(adaID).fetchAll(db) }

        #expect(entries.map(\.id) == [newer.id, older.id])
    }

    // MARK: - TokenLedger.balance

    private func entries(_ amounts: [Int]) -> [TokenLedgerEntry] {
        amounts.enumerated().map { index, amount in
            TokenLedgerEntry(
                id: UUID(-(100 + index)), profileID: adaID, amount: amount,
                reason: .brushSession, timestamp: testNow
            )
        }
    }

    @Test func balanceIsTheSum() {
        #expect(TokenLedger.balance(of: entries([1, 2, -1]), log: .none) == 2)
    }

    @Test func balanceIsAtLeastZero() {
        #expect(TokenLedger.balance(of: entries([1, -5]), log: .none) == 0)
    }

    @Test func balanceOfAnOverflowIsZeroAndLogsAnError() throws {
        let recorder = LogRecorder()

        #expect(TokenLedger.balance(of: entries([Int.max, 1]), log: recorder.log) == 0)

        let entry = try #require(recorder.entries.only)
        #expect(entry.message == "Token ledger sum overflow. Using a balance of 0.")
    }
}
