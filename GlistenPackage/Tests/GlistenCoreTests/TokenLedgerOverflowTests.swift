//
//  TokenLedgerOverflowTests.swift
//  GlistenCoreTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies { try $0.bootstrapDatabase() })
struct TokenLedgerOverflowTests {
    private let profileID = UUID(uuidString: "00000000-0000-0000-0000-0000000000D0")!
    private let fixedDate = Date(timeIntervalSince1970: 1_763_100_000)
    private let recorder = LogRecorder()

    /// A manager that logs to `recorder`.
    private func makeLoggingManager() -> ProfileManager {
        withDependencies {
            $0.glistenLog = recorder.log
        } operation: {
            ProfileManager()
        }
    }

    /// The overflow entries that the recorder holds. The profile ID is private.
    private var overflowEntries: [GlistenLog.Entry] {
        recorder.entries.filter { $0.message == "Token ledger sum overflow. Using a balance of 0." }
    }

    private func ledgerRows() throws -> [TokenLedgerEntry] {
        @Dependency(\.defaultDatabase) var database
        return try database.read { db in
            try TokenLedgerEntry.order(by: \.id).fetchAll(db)
        }
    }

    /// A version 2 file for one profile with the given ledger amounts.
    private func exportFile(amounts: [Int]) throws -> Data {
        let file = ExportV2.File(
            formatVersion: 2,
            profiles: [
                ExportV2.ProfileRecord(
                    id: profileID, name: "Overflow", birthday: fixedDate,
                    avatarImageData: nil, selectedAlbumIdentifier: nil,
                    imageRevealStyle: "Bubbles", tintColor: "Blue",
                    morningEnabled: false, morningHour: 7, morningMinute: 0,
                    eveningEnabled: false, eveningHour: 19, eveningMinute: 0,
                    lastCelebratedMilestone: 0, celebratedStreakStart: nil,
                    brushingEvents: [],
                    tokenLedgerEntries: amounts.enumerated().map { index, amount in
                        ExportV2.LedgerEntryRecord(
                            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1))!,
                            amount: amount,
                            reason: "brushSession",
                            timestamp: fixedDate,
                            brushingEventID: nil
                        )
                    }
                )
            ]
        )
        return try ExportV2.encoder().encode(file)
    }

    private func seedExistingData(_ manager: ProfileManager) {
        manager.addProfile(Profile(id: profileID, name: "Existing", birthday: fixedDate))
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profileID, amount: 4, reason: .brushSession, timestamp: fixedDate)
        ])
    }

    // MARK: - Import validation

    @Test
    func importWithOverflowingSumThrowsAndKeepsTheDatabase() throws {
        let manager = ProfileManager()
        seedExistingData(manager)
        let before = try ledgerRows()

        #expect(throws: ExportImportError.ledgerAmountOutOfRange(Int.max)) {
            try manager.importProfiles(from: exportFile(amounts: [Int.max, 1]))
        }

        #expect(try ledgerRows() == before)
        #expect(manager.profiles.map(\.name) == ["Existing"])
        #expect(manager.tokenBalance(for: profileID) == 4)
    }

    @Test
    func importWithAmountAboveTheLimitThrows() throws {
        let manager = ProfileManager()
        seedExistingData(manager)
        let before = try ledgerRows()
        let tooLarge = ExportV2.maximumLedgerAmount + 1

        #expect(throws: ExportImportError.ledgerAmountOutOfRange(tooLarge)) {
            try manager.importProfiles(from: exportFile(amounts: [tooLarge]))
        }
        #expect(throws: ExportImportError.ledgerAmountOutOfRange(-tooLarge)) {
            try manager.importProfiles(from: exportFile(amounts: [-tooLarge]))
        }
        #expect(throws: ExportImportError.ledgerAmountOutOfRange(Int.min)) {
            try manager.importProfiles(from: exportFile(amounts: [Int.min]))
        }
        #expect(try ledgerRows() == before)
    }

    @Test
    func importAtTheLimitSucceeds() throws {
        let manager = ProfileManager()
        let limit = ExportV2.maximumLedgerAmount

        try manager.importProfiles(from: exportFile(amounts: [limit, -limit, limit]))

        #expect(manager.tokenBalance(for: profileID) == limit)
    }

    /// The fetch reads the ledger newest first, like the manager. With this ledger, the
    /// insert order overflows, but newest first does not.
    @Test
    func fetchedBalanceUsesTheSameOrderAsTheManager() throws {
        let manager = ProfileManager()
        manager.addProfile(Profile(id: profileID, name: "Bad", birthday: fixedDate))
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profileID, amount: Int.max, reason: .brushSession, timestamp: fixedDate),
            TokenLedgerEntry(profileID: profileID, amount: 1, reason: .brushSession, timestamp: fixedDate.addingTimeInterval(1)),
            TokenLedgerEntry(profileID: profileID, amount: -1, reason: .brushSession, timestamp: fixedDate.addingTimeInterval(2))
        ])

        @Dependency(\.defaultDatabase) var database
        let fetched = try database.read { db in
            try ProfileActivityRequest(profileID: profileID).fetch(db)
        }
        #expect(manager.tokenBalance(for: profileID) == Int.max)
        #expect(fetched.tokenBalance == Int.max)
    }

    // MARK: - Balance readers with a ledger that is already bad

    @Test
    func tokenBalanceOfAnOverflowingLedgerLogsAnErrorAndIsZero() {
        let manager = makeLoggingManager()
        manager.addProfile(Profile(id: profileID, name: "Bad", birthday: fixedDate))
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profileID, amount: Int.max, reason: .brushSession, timestamp: fixedDate),
            TokenLedgerEntry(profileID: profileID, amount: 1, reason: .brushSession, timestamp: fixedDate)
        ])

        #expect(manager.tokenBalance(for: profileID) == 0)
        #expect(overflowEntries == [GlistenLog.Entry(
            category: .database,
            message: "Token ledger sum overflow. Using a balance of 0.",
            privateDetail: "profile \(profileID)"
        )])
    }

    @Test
    func tokenBalanceOfAnUnderflowingLedgerLogsAnErrorAndIsZero() {
        let manager = makeLoggingManager()
        manager.addProfile(Profile(id: profileID, name: "Bad", birthday: fixedDate))
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profileID, amount: Int.min, reason: .brushSession, timestamp: fixedDate),
            TokenLedgerEntry(profileID: profileID, amount: -1, reason: .brushSession, timestamp: fixedDate)
        ])

        #expect(manager.tokenBalance(for: profileID) == 0)
        #expect(overflowEntries.count == 1)
    }

    @Test
    func redeemWithAnOverflowingLedgerThrowsInsufficientTokens() {
        let manager = makeLoggingManager()
        manager.addProfile(Profile(id: profileID, name: "Bad", birthday: fixedDate))
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profileID, amount: Int.max, reason: .brushSession, timestamp: fixedDate),
            TokenLedgerEntry(profileID: profileID, amount: 1, reason: .brushSession, timestamp: fixedDate)
        ])
        // A broken streak, so the Streak Keeper is eligible and the balance check runs.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = calendar.startOfDay(for: fixedDate)
        for dayOffset in [-3, -2, 0] {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: today)!
            for hour in [8, 20] {
                manager.addEvent(BrushingEvent(
                    profileID: profileID,
                    timestamp: calendar.date(byAdding: .hour, value: hour, to: day)!
                ))
            }
        }

        #expect(throws: RewardError.insufficientTokens) {
            try manager.redeemStreakKeeper(
                for: profileID,
                now: calendar.date(byAdding: .hour, value: 21, to: today)!,
                calendar: calendar
            )
        }
        #expect(overflowEntries.count == 1)
    }
}
