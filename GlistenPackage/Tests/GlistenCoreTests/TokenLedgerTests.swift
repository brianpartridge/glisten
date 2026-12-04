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
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        #expect(manager.tokenBalance(for: profile.id) == 0)
    }

    @Test func addingEntriesIncreasesBalance() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession, timestamp: testNow),
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .dailyGoalBonus, timestamp: testNow)
        ])
        #expect(manager.tokenBalance(for: profile.id) == 2)
    }

    @Test func balanceClampsToZeroOnOverdraft() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: -50, reason: .streakKeeperRedemption, timestamp: testNow)
        ])
        #expect(manager.tokenBalance(for: profile.id) == 0)
    }

    @Test func balanceIsIsolatedToProfile() {
        let manager = ProfileManager()
        let p1 = Profile(name: "Alice", birthday: testBirthday)
        let p2 = Profile(name: "Bob", birthday: testBirthday)
        manager.addProfile(p1)
        manager.addProfile(p2)
        manager.addLedgerEntries([TokenLedgerEntry(profileID: p1.id, amount: 10, reason: .brushSession, timestamp: testNow)])
        #expect(manager.tokenBalance(for: p1.id) == 10)
        #expect(manager.tokenBalance(for: p2.id) == 0)
    }

    @Test func ledgerEntryPreservesBrushingEventID() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: testNow)
        manager.addEvent(event)
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession, timestamp: testNow, brushingEventID: event.id)
        ])
        let entries = manager.ledgerEntries(for: profile.id)
        #expect(entries.count == 1)
        #expect(entries.first?.brushingEventID == event.id)
    }

    @Test func ledgerBrushingEventIDIsNulledWhenBrushingEventDeleted() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: testNow)
        manager.addEvent(event)
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession, timestamp: testNow, brushingEventID: event.id)
        ])
        manager.deleteEvent(event)
        let entries = manager.ledgerEntries(for: profile.id)
        #expect(entries.count == 1)
        #expect(entries.first?.brushingEventID == nil)
    }

    @Test func ledgerEntriesCascadeDeleteWithProfile() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 5, reason: .brushSession, timestamp: testNow)])
        manager.deleteProfile(profile)
        #expect(manager.tokenBalance(for: profile.id) == 0)
    }

    // MARK: - Streak Keeper Opportunity

    private func seedBrokenStreak(_ manager: ProfileManager, profile: Profile, now: Date, cal: Calendar, days: Int = 1) {
        // Complete days -(days+1) ... -2, leaving yesterday empty.
        for offset in -(days + 1) ... -2 {
            let day = cal.date(byAdding: .day, value: offset, to: now)!
            manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!))
            manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!))
        }
    }

    @Test func noOpportunityWithNoHistory() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        #expect(manager.streakKeeperOpportunity(for: profile.id, now: testNow, calendar: testCalendar) == nil)
    }

    @Test func noOpportunityWhenYesterdayComplete() {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!))
        #expect(manager.streakKeeperOpportunity(for: profile.id, now: now, calendar: cal) == nil)
    }

    @Test func opportunityWhenYesterdayMissedAfterStreak() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal, days: 3)
        let opp = try #require(manager.streakKeeperOpportunity(for: profile.id, now: now, calendar: cal))
        #expect(opp.brokenStreakLength == 3)
        #expect(opp.syntheticEventsNeeded == 2)
    }

    // MARK: - Streak Keeper Redemption

    @Test func redeemStreakKeeperFailsWhenNotEligible() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost,
            reason: .brushSession,
            timestamp: testNow
        )])
        #expect(throws: RewardError.streakKeeperNotEligible) {
            try manager.redeemStreakKeeper(for: profile.id, now: testNow, calendar: testCalendar)
        }
    }

    @Test func redeemStreakKeeperFailsWithInsufficientTokens() {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal)
        manager.addLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost - 1,
            reason: .brushSession,
            timestamp: testNow
        )])
        #expect(throws: RewardError.insufficientTokens) {
            try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)
        }
        // Nothing was written.
        #expect(manager.events(for: profile.id).count == 2)
        #expect(manager.tokenBalance(for: profile.id) == RewardItem.streakKeeper.cost - 1)
    }

    @Test func redeemStreakKeeperDeductsTokensAndRestoresStreak() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal, days: 2)
        manager.addLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost + 5,
            reason: .brushSession,
            timestamp: testNow
        )])

        let opp = try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)

        #expect(manager.tokenBalance(for: profile.id) == 5)
        let allEvents = manager.events(for: profile.id)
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
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal)
        manager.addLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost,
            reason: .brushSession,
            timestamp: testNow
        )])

        try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)

        let allEvents = manager.events(for: profile.id)
        let yesterdayEvents = allEvents.filter { cal.isDate($0.timestamp, inSameDayAs: yesterday) }
        #expect(yesterdayEvents.count == 2)
        #expect(yesterdayEvents.allSatisfy { $0.isStreakKeeper })

        let debit = try #require(manager.ledgerEntries(for: profile.id).first { $0.reason == .streakKeeperRedemption })
        #expect(debit.amount == -RewardItem.streakKeeper.cost)
        #expect(yesterdayEvents.contains { $0.id == debit.brushingEventID })
    }

    @Test func redeemStreakKeeperInsertsOnlyOneEventForPartialDay() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        manager.addLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost,
            reason: .brushSession,
            timestamp: testNow
        )])

        try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)

        let yesterdayEvents = manager.events(for: profile.id).filter { cal.isDate($0.timestamp, inSameDayAs: yesterday) }
        #expect(yesterdayEvents.count == 2)
        #expect(yesterdayEvents.filter(\.isStreakKeeper).count == 1)
    }

    @Test func redeemStreakKeeperCannotBeRepeated() throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, now: now, cal: cal)
        manager.addLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost * 2,
            reason: .brushSession,
            timestamp: testNow
        )])

        try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)
        #expect(throws: RewardError.streakKeeperNotEligible) {
            try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)
        }
        #expect(manager.tokenBalance(for: profile.id) == RewardItem.streakKeeper.cost)
    }
}
