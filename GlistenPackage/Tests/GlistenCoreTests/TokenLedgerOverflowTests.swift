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
@Suite(.dependencies {
    $0.uuid = .incrementing
    try $0.bootstrapDatabase()
})
struct TokenLedgerOverflowTests {
    private let profileID = UUID(-1)
    private let fixedDate = Date(timeIntervalSince1970: 1_763_100_000)
    private let recorder = LogRecorder()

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
                            id: UUID(-(100 + index)),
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

    private func seedExistingData() {
        insertProfile(Profile(id: profileID, name: "Existing", birthday: fixedDate))
        insertLedgerEntries([
            TokenLedgerEntry(id: UUID(-1001), profileID: profileID, amount: 4, reason: .brushSession, timestamp: fixedDate)
        ])
    }

    // MARK: - Import validation

    @Test
    func importWithOverflowingSumThrowsAndKeepsTheDatabase() throws {
        seedExistingData()
        let before = try ledgerRows()

        #expect(throws: ExportImportError.ledgerAmountOutOfRange(Int.max)) {
            try DataTransfer.importExport(exportFile(amounts: [Int.max, 1]))
        }

        #expect(try ledgerRows() == before)
        #expect(allProfiles().map(\.name) == ["Existing"])
        #expect(storedTokenBalance(for: profileID) == 4)
    }

    @Test
    func importWithAmountAboveTheLimitThrows() throws {
        seedExistingData()
        let before = try ledgerRows()
        let tooLarge = ExportV2.maximumLedgerAmount + 1

        #expect(throws: ExportImportError.ledgerAmountOutOfRange(tooLarge)) {
            try DataTransfer.importExport(exportFile(amounts: [tooLarge]))
        }
        #expect(throws: ExportImportError.ledgerAmountOutOfRange(-tooLarge)) {
            try DataTransfer.importExport(exportFile(amounts: [-tooLarge]))
        }
        #expect(throws: ExportImportError.ledgerAmountOutOfRange(Int.min)) {
            try DataTransfer.importExport(exportFile(amounts: [Int.min]))
        }
        #expect(try ledgerRows() == before)
    }

    @Test(.tags(.io), .dependency(\.fileSystem, RealFileSystem()))
    func importAtTheLimitSucceeds() throws {
        let limit = ExportV2.maximumLedgerAmount

        try DataTransfer.importExport(exportFile(amounts: [limit, -limit, limit]))

        #expect(storedTokenBalance(for: profileID) == limit)
    }

    /// The fetch reads the ledger newest first, like each balance reader. With this ledger,
    /// the insert order overflows, but newest first does not.
    @Test
    func fetchedBalanceUsesTheNewestFirstOrder() throws {
        insertProfile(Profile(id: profileID, name: "Bad", birthday: fixedDate))
        insertLedgerEntries([
            TokenLedgerEntry(id: UUID(-1002), profileID: profileID, amount: Int.max, reason: .brushSession, timestamp: fixedDate),
            TokenLedgerEntry(
                id: UUID(-1003),
                profileID: profileID,
                amount: 1,
                reason: .brushSession,
                timestamp: fixedDate.addingTimeInterval(1)
            ),
            TokenLedgerEntry(
                id: UUID(-1004),
                profileID: profileID,
                amount: -1,
                reason: .brushSession,
                timestamp: fixedDate.addingTimeInterval(2)
            )
        ])

        @Dependency(\.defaultDatabase) var database
        let fetched = try database.read { db in
            try ProfileActivityRequest(profileID: profileID).fetch(db)
        }
        #expect(storedTokenBalance(for: profileID) == Int.max)
        #expect(fetched.tokenBalance == Int.max)
    }

    // MARK: - Balance readers with a ledger that is already bad

    @Test
    func tokenBalanceOfAnOverflowingLedgerLogsAnErrorAndIsZero() {
        insertProfile(Profile(id: profileID, name: "Bad", birthday: fixedDate))
        insertLedgerEntries([
            TokenLedgerEntry(id: UUID(-1005), profileID: profileID, amount: Int.max, reason: .brushSession, timestamp: fixedDate),
            TokenLedgerEntry(id: UUID(-1006), profileID: profileID, amount: 1, reason: .brushSession, timestamp: fixedDate)
        ])

        #expect(storedTokenBalance(for: profileID, log: recorder.log) == 0)
        #expect(overflowEntries == [GlistenLog.Entry(
            category: .database,
            message: "Token ledger sum overflow. Using a balance of 0.",
            privateDetail: "profile \(profileID)"
        )])
    }

    @Test
    func tokenBalanceOfAnUnderflowingLedgerLogsAnErrorAndIsZero() {
        insertProfile(Profile(id: profileID, name: "Bad", birthday: fixedDate))
        insertLedgerEntries([
            TokenLedgerEntry(id: UUID(-1007), profileID: profileID, amount: Int.min, reason: .brushSession, timestamp: fixedDate),
            TokenLedgerEntry(id: UUID(-1008), profileID: profileID, amount: -1, reason: .brushSession, timestamp: fixedDate)
        ])

        #expect(storedTokenBalance(for: profileID, log: recorder.log) == 0)
        #expect(overflowEntries.count == 1)
    }

    @Test
    func redeemWithAnOverflowingLedgerThrowsInsufficientTokens() {
        insertProfile(Profile(id: profileID, name: "Bad", birthday: fixedDate))
        insertLedgerEntries([
            TokenLedgerEntry(id: UUID(-1009), profileID: profileID, amount: Int.max, reason: .brushSession, timestamp: fixedDate),
            TokenLedgerEntry(id: UUID(-1010), profileID: profileID, amount: 1, reason: .brushSession, timestamp: fixedDate)
        ])
        // A broken streak, so the Streak Keeper is eligible and the balance check runs.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = calendar.startOfDay(for: fixedDate)
        for dayOffset in [-3, -2, 0] {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: today)!
            for hour in [8, 20] {
                insertEvent(BrushingEvent(
                    id: testID(site: 1, day: dayOffset, hour: hour),
                    profileID: profileID,
                    timestamp: calendar.date(byAdding: .hour, value: hour, to: day)!
                ))
            }
        }

        #expect(throws: RewardError.insufficientTokens) {
            try redeemStreakKeeper(
                for: profileID,
                now: calendar.date(byAdding: .hour, value: 21, to: today)!,
                calendar: calendar,
                log: recorder.log
            )
        }
        #expect(overflowEntries.count == 1)
    }
}
