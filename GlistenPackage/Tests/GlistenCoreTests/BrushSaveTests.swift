//
//  BrushSaveTests.swift
//  GlistenCoreTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

/// A brush saves its event and its tokens in one transaction (issue #68). When the save fails,
/// the completion card shows no success.
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))
    try $0.bootstrapDatabase()
})
@MainActor
struct BrushSaveTests {
    @Dependency(\.defaultDatabase) private var database

    private func makeVM(
        profile: Profile,
        onBrushingCompleted: (() -> Void)? = nil
    ) -> BrushingActivityViewModel {
        BrushingActivityViewModel(
            profile: profile,
            photoService: FakePhotoService(),
            dismiss: {},
            onBrushingCompleted: onBrushingCompleted,
            brushingDuration: 5
        )
    }

    /// Makes each insert into the ledger fail. The event insert comes first in the
    /// transaction, so a failure here checks that the event insert rolls back.
    private func failLedgerInserts() throws {
        try database.write { db in
            try db.execute(sql: """
                CREATE TEMP TRIGGER "failLedgerInsert" BEFORE INSERT ON "tokenLedgerEntries"
                BEGIN
                    SELECT RAISE(ABORT, 'test: ledger insert fails');
                END
                """)
        }
    }

    private func rowCounts() throws -> (events: Int, ledger: Int) {
        try database.read { db in
            (try BrushingEvent.fetchCount(db), try TokenLedgerEntry.fetchCount(db))
        }
    }

    // MARK: - BrushSave.write in one transaction

    @Test func saveBrushWritesTheEventAndItsTokens() throws {
        let profile = Profile(id: UUID(-1001), name: "Ada", birthday: testBirthday)
        insertProfile(profile)
        let event = BrushingEvent(id: UUID(-1002), profileID: profile.id, timestamp: testNow, photoLocalIdentifier: "photo-1")

        let save = try saveBrush(event, now: testNow, calendar: testCalendar)

        #expect(save.event == event)
        #expect(save.allEvents == [event])
        #expect(save.ledgerEntries.map(\.reason) == [.brushSession])
        #expect(save.ledgerEntries.allSatisfy { $0.brushingEventID == event.id })
        #expect(storedEvents(for: profile.id) == [event])
        #expect(storedLedgerEntries(for: profile.id) == save.ledgerEntries)
    }

    @Test func saveBrushCountsTheNewEventForTheDailyGoal() throws {
        let profile = Profile(id: UUID(-1003), name: "Ada", birthday: testBirthday)
        insertProfile(profile)
        let earlier = BrushingEvent(id: UUID(-1004), profileID: profile.id, timestamp: testNow.addingTimeInterval(-60))
        insertEvent(earlier)
        let event = BrushingEvent(id: UUID(-1005), profileID: profile.id, timestamp: testNow)

        let save = try saveBrush(event, now: testNow, calendar: testCalendar)

        #expect(save.allEvents.map(\.id) == [event.id, earlier.id])
        #expect(save.ledgerEntries.map(\.reason) == [.brushSession, .dailyGoalBonus])
        #expect(storedTokenBalance(for: profile.id) == 2)
    }

    @Test func saveBrushWritesNothingWhenTheLedgerInsertFails() throws {
        let profile = Profile(id: UUID(-1006), name: "Ada", birthday: testBirthday)
        insertProfile(profile)
        try failLedgerInserts()

        #expect(throws: DatabaseError.self) {
            try saveBrush(
                BrushingEvent(id: UUID(-1007), profileID: profile.id, timestamp: testNow),
                now: testNow,
                calendar: testCalendar
            )
        }

        let counts = try rowCounts()
        #expect(counts.events == 0)
        #expect(counts.ledger == 0)
    }

    @Test func saveBrushThrowsForAProfileThatIsNotInTheDatabase() throws {
        #expect(throws: DatabaseError.self) {
            try saveBrush(
                BrushingEvent(id: UUID(-1008), profileID: UUID(-1), timestamp: testNow),
                now: testNow,
                calendar: testCalendar
            )
        }

        let counts = try rowCounts()
        #expect(counts.events == 0)
        #expect(counts.ledger == 0)
    }

    // MARK: - Completion card

    @Test func completionAfterAFailedSaveShowsNoSuccess() throws {
        let profile = Profile(id: UUID(-1009), name: "Ada", birthday: testBirthday)
        insertProfile(profile)
        // The first brush of today is in the database, so a saved brush would complete the day.
        insertEvent(BrushingEvent(id: UUID(-1010), profileID: profile.id, timestamp: testNow.addingTimeInterval(-60)))
        try failLedgerInserts()
        var completedCount = 0
        let vm = makeVM(profile: profile, onBrushingCompleted: { completedCount += 1 })

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(vm.state.saveFailed)
        #expect(vm.state.completionSummaryItems.isEmpty)
        #expect(vm.state.tokensEarnedThisSession == 0)
        #expect(vm.state.isDayComplete == false)
        #expect(vm.state.completionStreakMessage == nil)
        // The photo still shows in full.
        #expect(vm.state.imagePresentation == .scaledFullScreenImage)
        // No milestone check runs.
        #expect(completedCount == 0)
        let counts = try rowCounts()
        #expect(counts.events == 1)
        #expect(counts.ledger == 0)
    }

    @Test func aFailedSaveIsLogged() throws {
        let profile = Profile(id: UUID(-1011), name: "Ada", birthday: testBirthday)
        insertProfile(profile)
        try failLedgerInserts()
        let recorder = LogRecorder()
        let vm = withDependencies {
            $0.glistenLog = recorder.log
        } operation: {
            makeVM(profile: profile)
        }

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        let entries = recorder.entries
        try #require(entries.count == 1)
        #expect(entries[0].category == .database)
        #expect(entries[0].errorType?.contains("DatabaseError") == true)
        #expect(entries[0].message.contains("Ada") == false)
    }

    @Test func noConfettiAfterAFailedSave() throws {
        let profile = Profile(id: UUID(-1012), name: "Ada", birthday: testBirthday)
        insertProfile(profile)
        try failLedgerInserts()
        let vm = makeVM(profile: profile)

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)
        vm.completionCardCentered(at: CGPoint(x: 10, y: 20))
        vm.confettiOriginChanged(to: CGPoint(x: 10, y: 20))

        #expect(vm.state.showConfetti == false)
    }

    @Test func completionAfterASuccessfulSaveShowsTheSavedTokens() throws {
        let profile = Profile(id: UUID(-1013), name: "Ada", birthday: testBirthday)
        insertProfile(profile)
        var completedCount = 0
        let vm = makeVM(profile: profile, onBrushingCompleted: { completedCount += 1 })

        vm.handleBrushingStateChange(oldValue: .brushing(elapsed: 5), newValue: .completed)

        #expect(vm.state.saveFailed == false)
        #expect(vm.state.completionSummaryItems.map(\.id) == ["tokens"])
        #expect(vm.state.tokensEarnedThisSession == storedTokenBalance(for: profile.id))
        #expect(completedCount == 1)
        let counts = try rowCounts()
        #expect(counts.events == 1)
        #expect(counts.ledger == 1)
        // The ids come from `@Dependency(\.uuid)`: the event, then its ledger entry.
        #expect(storedEvents(for: profile.id).map(\.id) == [UUID(0)])
        #expect(storedLedgerEntries(for: profile.id).map(\.id) == [UUID(1)])
    }
}
