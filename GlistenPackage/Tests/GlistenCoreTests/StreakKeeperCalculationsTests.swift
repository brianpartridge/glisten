//
//  StreakKeeperCalculationsTests.swift
//  GlistenTests
//

import Testing
import Dependencies
import Foundation
@testable import GlistenCore

struct StreakKeeperCalculationsTests {
    // These events are never stored, so they need no real profile.
    private let profileID = UUID(-1)
    private let uuid = UUIDGenerator.incrementing

    private let calendar = testCalendar
    // Fixed reference: 2026-10-11 at 15:00 UTC
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 11, hour: 15))!
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
    }

    private func event(dayOffset: Int, hour: Int) -> BrushingEvent {
        BrushingEvent(
            id: testID(site: 1, day: dayOffset, hour: hour),
            profileID: profileID,
            timestamp: calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day(dayOffset))!
        )
    }

    private func completeDay(_ offset: Int) -> [BrushingEvent] {
        [event(dayOffset: offset, hour: 8), event(dayOffset: offset, hour: 20)]
    }

    private func completeDays(_ offsets: ClosedRange<Int>) -> [BrushingEvent] {
        offsets.flatMap { completeDay($0) }
    }

    // MARK: - No opportunity

    @Test func noHistoryHasNoOpportunity() {
        #expect(StreakKeeperCalculations.opportunity(events: [], referenceDate: now, calendar: calendar) == nil)
    }

    @Test func unbrokenStreakHasNoOpportunity() {
        let events = completeDays(-3 ... -1)
        #expect(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar) == nil)
    }

    @Test func unbrokenStreakIncludingTodayHasNoOpportunity() {
        let events = completeDays(-3 ... 0)
        #expect(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar) == nil)
    }

    @Test func missedYesterdayWithNoPriorStreakHasNoOpportunity() {
        // Day -2 incomplete (one brush), so there is nothing to save.
        let events = [event(dayOffset: -2, hour: 8)]
        #expect(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar) == nil)
    }

    @Test func twoDayGapHasNoOpportunity() {
        // Streak through day -4, then days -3 and -2 missed, yesterday complete.
        let events = completeDays(-6 ... -4) + completeDay(-1)
        #expect(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar) == nil)
    }

    @Test func twoDayGapEndingYesterdayHasNoOpportunity() {
        // Streak through day -3, days -2 and -1 missed.
        let events = completeDays(-5 ... -3)
        #expect(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar) == nil)
    }

    // MARK: - Gap is yesterday

    @Test func missedYesterdayAfterStreakIsOpportunity() throws {
        let events = completeDays(-4 ... -2)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(calendar.isDate(opp.gapDay, inSameDayAs: day(-1)))
        #expect(opp.existingBrushCount == 0)
        #expect(opp.syntheticEventsNeeded == 2)
        #expect(opp.brokenStreakLength == 3)
        #expect(opp.currentRunLength == 0)
        #expect(opp.resultingStreakLength == 4)
    }

    @Test func partialYesterdayNeedsOneEvent() throws {
        let events = completeDays(-4 ... -2) + [event(dayOffset: -1, hour: 8)]
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(opp.existingBrushCount == 1)
        #expect(opp.syntheticEventsNeeded == 1)
        #expect(opp.brokenStreakLength == 3)
    }

    @Test func missedYesterdayWithTodayCompleteCountsCurrentRun() throws {
        let events = completeDays(-4 ... -2) + completeDay(0)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(calendar.isDate(opp.gapDay, inSameDayAs: day(-1)))
        #expect(opp.brokenStreakLength == 3)
        #expect(opp.currentRunLength == 1)
        #expect(opp.resultingStreakLength == 5)
    }

    @Test func todayPartialDoesNotAffectGapDetection() throws {
        // One brush today doesn't start a run; yesterday is still the gap.
        let events = completeDays(-4 ... -2) + [event(dayOffset: 0, hour: 8)]
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(calendar.isDate(opp.gapDay, inSameDayAs: day(-1)))
        #expect(opp.currentRunLength == 0)
    }

    // MARK: - Gap is before a current run

    @Test func gapBeforeCurrentRunIsFound() throws {
        // Streak -7...-4, missed -3, current run -2...-1 (today not yet complete).
        let events = completeDays(-7 ... -4) + completeDays(-2 ... -1)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(calendar.isDate(opp.gapDay, inSameDayAs: day(-3)))
        #expect(opp.brokenStreakLength == 4)
        #expect(opp.currentRunLength == 2)
        #expect(opp.resultingStreakLength == 7)
    }

    @Test func gapBeforeCurrentRunIncludingToday() throws {
        let events = completeDays(-7 ... -4) + completeDays(-2 ... 0)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(calendar.isDate(opp.gapDay, inSameDayAs: day(-3)))
        #expect(opp.currentRunLength == 3)
        #expect(opp.resultingStreakLength == 8)
    }

    @Test func onlyMostRecentGapIsConsidered() throws {
        // Older gap at -9, newer gap at -3. Only -3 is offered.
        let events = completeDays(-12 ... -10) + completeDays(-8 ... -4) + completeDays(-2 ... -1)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(calendar.isDate(opp.gapDay, inSameDayAs: day(-3)))
        #expect(opp.brokenStreakLength == 5)
    }

    // MARK: - Synthetic events

    @Test func syntheticEventsFillEmptyDayWithMorningAndEvening() throws {
        let events = completeDays(-4 ... -2)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        let profileID = UUID(-2)
        let synthetic = StreakKeeperCalculations.syntheticEvents(
            profileID: profileID,
            for: opp,
            existingEvents: events,
            calendar: calendar,
            makeID: { uuid() }
        )
        #expect(synthetic.count == 2)
        #expect(synthetic.allSatisfy { $0.isStreakKeeper && $0.profileID == profileID })
        #expect(synthetic.allSatisfy { calendar.isDate($0.timestamp, inSameDayAs: day(-1)) })
        let hours = synthetic.map { calendar.component(.hour, from: $0.timestamp) }.sorted()
        #expect(hours == [StreakKeeperCalculations.morningHour, StreakKeeperCalculations.eveningHour])
        // Each event gets its id from `makeID`, in order.
        #expect(synthetic.map(\.id) == [UUID(0), UUID(1)])
    }

    @Test func syntheticEventAvoidsSlotNearExistingMorningBrush() throws {
        let events = completeDays(-4 ... -2) + [event(dayOffset: -1, hour: 7)]
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        let synthetic = StreakKeeperCalculations.syntheticEvents(
            profileID: UUID(-2),
            for: opp,
            existingEvents: events,
            calendar: calendar,
            makeID: { uuid() }
        )
        try #require(synthetic.count == 1)
        #expect(calendar.component(.hour, from: synthetic[0].timestamp) == StreakKeeperCalculations.eveningHour)
    }

    @Test func syntheticEventAvoidsSlotNearExistingEveningBrush() throws {
        let events = completeDays(-4 ... -2) + [event(dayOffset: -1, hour: 21)]
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        let synthetic = StreakKeeperCalculations.syntheticEvents(
            profileID: UUID(-2),
            for: opp,
            existingEvents: events,
            calendar: calendar,
            makeID: { uuid() }
        )
        try #require(synthetic.count == 1)
        #expect(calendar.component(.hour, from: synthetic[0].timestamp) == StreakKeeperCalculations.morningHour)
    }

    @Test func completingGapRestoresFullStreak() throws {
        let events = completeDays(-7 ... -4) + completeDays(-2 ... -1)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        let synthetic = StreakKeeperCalculations.syntheticEvents(
            profileID: UUID(-2),
            for: opp,
            existingEvents: events,
            calendar: calendar,
            makeID: { uuid() }
        )
        let restored = StreakCalculations.currentStreak(from: events + synthetic, referenceDate: now, calendar: calendar)
        #expect(restored == opp.resultingStreakLength)
    }

    // MARK: - Recency

    @Test func gapYesterdayIsRecent() throws {
        let events = completeDays(-4 ... -2)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(StreakKeeperCalculations.isRecent(opp, referenceDate: now, calendar: calendar))
    }

    @Test func gapAtWindowEdgeIsRecent() throws {
        // Gap at -7, current run -6...-1.
        let events = completeDays(-10 ... -8) + completeDays(-6 ... -1)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(calendar.isDate(opp.gapDay, inSameDayAs: day(-7)))
        #expect(StreakKeeperCalculations.isRecent(opp, referenceDate: now, calendar: calendar))
    }

    @Test func gapBeyondWindowIsNotRecent() throws {
        // Gap at -8, current run -7...-1.
        let events = completeDays(-11 ... -9) + completeDays(-7 ... -1)
        let opp = try #require(StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar))
        #expect(calendar.isDate(opp.gapDay, inSameDayAs: day(-8)))
        #expect(StreakKeeperCalculations.isRecent(opp, referenceDate: now, calendar: calendar) == false)
    }
}
