//
//  TokenLedgerTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies { try $0.bootstrapDatabase() })
@MainActor
struct TokenLedgerTests {

    // MARK: - Balance

    @Test func tokenBalanceStartsAtZero() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        #expect(storedTokenBalance(for: profile.id) == 0)
    }

    @Test func addingEntriesIncreasesBalance() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        insertLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession, timestamp: testNow),
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .dailyGoalBonus, timestamp: testNow)
        ])
        #expect(storedTokenBalance(for: profile.id) == 2)
    }

    @Test func balanceClampsToZeroOnOverdraft() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        insertLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: -50, reason: .streakKeeperRedemption, timestamp: testNow)
        ])
        #expect(storedTokenBalance(for: profile.id) == 0)
    }

    @Test func balanceIsIsolatedToProfile() {
        let p1 = Profile(name: "Alice", birthday: testBirthday)
        let p2 = Profile(name: "Bob", birthday: testBirthday)
        insertProfile(p1)
        insertProfile(p2)
        insertLedgerEntries([TokenLedgerEntry(profileID: p1.id, amount: 10, reason: .brushSession, timestamp: testNow)])
        #expect(storedTokenBalance(for: p1.id) == 10)
        #expect(storedTokenBalance(for: p2.id) == 0)
    }

    @Test func ledgerEntryPreservesBrushingEventID() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: testNow)
        insertEvent(event)
        insertLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession, timestamp: testNow, brushingEventID: event.id)
        ])
        let entries = storedLedgerEntries(for: profile.id)
        #expect(entries.count == 1)
        #expect(entries.first?.brushingEventID == event.id)
    }

    @Test func ledgerBrushingEventIDIsNulledWhenBrushingEventDeleted() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: testNow)
        insertEvent(event)
        insertLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession, timestamp: testNow, brushingEventID: event.id)
        ])
        deleteEvent(event)
        let entries = storedLedgerEntries(for: profile.id)
        #expect(entries.count == 1)
        #expect(entries.first?.brushingEventID == nil)
    }

    @Test func ledgerEntriesCascadeDeleteWithProfile() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        insertLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 5, reason: .brushSession, timestamp: testNow)])
        deleteProfile(profile)
        #expect(storedTokenBalance(for: profile.id) == 0)
    }

    // MARK: - Streak Keeper Opportunity

    private func seedBrokenStreak(_ manager: ProfileManager, profile: Profile, now: Date, cal: Calendar, days: Int = 1) {
        // Complete days -(days+1) ... -2, leaving yesterday empty.
        for offset in -(days + 1) ... -2 {
            let day = cal.date(byAdding: .day, value: offset, to: now)!
            insertEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!))
            insertEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!))
        }
    }

    @Test func noOpportunityWithNoHistory() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        #expect(streakKeeperOpportunity(for: profile.id, now: testNow, calendar: testCalendar) == nil)
    }

    @Test func noOpportunityWhenYesterdayComplete() {
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!))
        #expect(streakKeeperOpportunity(for: profile.id, now: now, calendar: cal) == nil)
    }

    @Test func opportunityWhenYesterdayMissedAfterStreak() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal, days: 3)
        let opp = try #require(streakKeeperOpportunity(for: profile.id, now: now, calendar: cal))
        #expect(opp.brokenStreakLength == 3)
        #expect(opp.syntheticEventsNeeded == 2)
    }

    // MARK: - Streak Keeper Redemption

    @Test func redeemStreakKeeperFailsWhenNotEligible() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        insertLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost,
            reason: .brushSession,
            timestamp: testNow
        )])
        #expect(throws: RewardError.streakKeeperNotEligible) {
            try redeemStreakKeeper(for: profile.id, now: testNow, calendar: testCalendar)
        }
    }

    @Test func redeemStreakKeeperFailsWithInsufficientTokens() {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal)
        insertLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost - 1,
            reason: .brushSession,
            timestamp: testNow
        )])
        #expect(throws: RewardError.insufficientTokens) {
            try redeemStreakKeeper(for: profile.id, now: now, calendar: cal)
        }
        // Nothing was written.
        #expect(storedEvents(for: profile.id).count == 2)
        #expect(storedTokenBalance(for: profile.id) == RewardItem.streakKeeper.cost - 1)
    }

    @Test func redeemStreakKeeperDeductsTokensAndRestoresStreak() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal, days: 2)
        insertLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost + 5,
            reason: .brushSession,
            timestamp: testNow
        )])

        let redemption = try redeemStreakKeeper(for: profile.id, now: now, calendar: cal)
        let opp = redemption.opportunity

        #expect(redemption.isGapDayComplete)
        #expect(storedTokenBalance(for: profile.id) == 5)
        let allEvents = storedEvents(for: profile.id)
        #expect(StreakCalculations.isDayComplete(yesterday, events: allEvents, calendar: cal))
        #expect(StreakCalculations.currentStreak(from: allEvents, referenceDate: now, calendar: cal) == opp.resultingStreakLength)
        #expect(opp.resultingStreakLength == 3)
    }

    @Test func redeemStreakKeeperInsertsStreakKeeperEventsAndLinksDebit() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal)
        insertLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost,
            reason: .brushSession,
            timestamp: testNow
        )])

        try redeemStreakKeeper(for: profile.id, now: now, calendar: cal)

        let allEvents = storedEvents(for: profile.id)
        let yesterdayEvents = allEvents.filter { cal.isDate($0.timestamp, inSameDayAs: yesterday) }
        #expect(yesterdayEvents.count == 2)
        #expect(yesterdayEvents.allSatisfy { $0.isStreakKeeper })

        let debit = try #require(storedLedgerEntries(for: profile.id).first { $0.reason == .streakKeeperRedemption })
        #expect(debit.amount == -RewardItem.streakKeeper.cost)
        #expect(yesterdayEvents.contains { $0.id == debit.brushingEventID })
    }

    @Test func redeemStreakKeeperInsertsOnlyOneEventForPartialDay() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal)
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        insertLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost,
            reason: .brushSession,
            timestamp: testNow
        )])

        try redeemStreakKeeper(for: profile.id, now: now, calendar: cal)

        let yesterdayEvents = storedEvents(for: profile.id).filter { cal.isDate($0.timestamp, inSameDayAs: yesterday) }
        #expect(yesterdayEvents.count == 2)
        #expect(yesterdayEvents.filter(\.isStreakKeeper).count == 1)
    }

    @Test func redeemStreakKeeperCannotBeRepeated() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal)
        insertLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost * 2,
            reason: .brushSession,
            timestamp: testNow
        )])

        try redeemStreakKeeper(for: profile.id, now: now, calendar: cal)
        #expect(throws: RewardError.streakKeeperNotEligible) {
            try redeemStreakKeeper(for: profile.id, now: now, calendar: cal)
        }
        #expect(storedTokenBalance(for: profile.id) == RewardItem.streakKeeper.cost)
    }
}
