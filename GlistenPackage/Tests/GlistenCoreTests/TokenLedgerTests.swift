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
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        #expect(manager.tokenBalance(for: profile.id) == 0)
    }

    @Test func addingEntriesIncreasesBalance() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession),
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .dailyGoalBonus),
        ])
        #expect(manager.tokenBalance(for: profile.id) == 2)
    }

    @Test func balanceClampsToZeroOnOverdraft() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: -50, reason: .streakKeeperRedemption),
        ])
        #expect(manager.tokenBalance(for: profile.id) == 0)
    }

    @Test func balanceIsIsolatedToProfile() {
        let manager = ProfileManager()
        let p1 = Profile(name: "Alice")
        let p2 = Profile(name: "Bob")
        manager.addProfile(p1)
        manager.addProfile(p2)
        manager.addLedgerEntries([TokenLedgerEntry(profileID: p1.id, amount: 10, reason: .brushSession)])
        #expect(manager.tokenBalance(for: p1.id) == 10)
        #expect(manager.tokenBalance(for: p2.id) == 0)
    }

    @Test func ledgerEntryPreservesBrushingEventID() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: Date())
        manager.addEvent(event)
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession, brushingEventID: event.id),
        ])
        let entries = manager.ledgerEntries(for: profile.id)
        #expect(entries.count == 1)
        #expect(entries.first?.brushingEventID == event.id)
    }

    @Test func ledgerBrushingEventIDIsNulledWhenBrushingEventDeleted() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: Date())
        manager.addEvent(event)
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 1, reason: .brushSession, brushingEventID: event.id),
        ])
        manager.deleteEvent(event)
        let entries = manager.ledgerEntries(for: profile.id)
        #expect(entries.count == 1)
        #expect(entries.first?.brushingEventID == nil)
    }

    @Test func ledgerEntriesCascadeDeleteWithProfile() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 5, reason: .brushSession)])
        manager.deleteProfile(profile)
        #expect(manager.tokenBalance(for: profile.id) == 0)
    }

    // MARK: - Streak Keeper Eligibility

    @Test func streakKeeperNotEligibleWithNoHistory() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        #expect(manager.streakKeeperEligible(for: profile.id) == false)
    }

    @Test func streakKeeperNotEligibleWhenYesterdayComplete() {
        let manager = ProfileManager()
        let cal = Calendar.current
        let now = Date()
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!))
        #expect(manager.streakKeeperEligible(for: profile.id, now: now, calendar: cal) == false)
    }

    @Test func streakKeeperEligibleWhenYesterdayMissed() {
        let manager = ProfileManager()
        let cal = Calendar.current
        let now = Date()
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: now)!
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: twoDaysAgo)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: twoDaysAgo)!))
        #expect(manager.streakKeeperEligible(for: profile.id, now: now, calendar: cal) == true)
    }

    @Test func streakKeeperNotEligibleWhenDayBeforeYesterdayIncomplete() {
        let manager = ProfileManager()
        let cal = Calendar.current
        let now = Date()
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: now)!
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        // Only one event two days ago — day is incomplete
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: twoDaysAgo)!))
        #expect(manager.streakKeeperEligible(for: profile.id, now: now, calendar: cal) == false)
    }

    // MARK: - Streak Keeper Redemption

    @Test func redeemStreakKeeperFailsWhenNotEligible() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 25, reason: .brushSession)])
        #expect(throws: RewardError.streakKeeperNotEligible) {
            try manager.redeemStreakKeeper(for: profile.id)
        }
    }

    @Test func redeemStreakKeeperFailsWithInsufficientTokens() {
        let manager = ProfileManager()
        let cal = Calendar.current
        let now = Date()
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: now)!
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: twoDaysAgo)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: twoDaysAgo)!))
        // Balance is 0 — not enough tokens
        #expect(throws: RewardError.insufficientTokens) {
            try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)
        }
    }

    @Test func redeemStreakKeeperDeductsTokensAndRestoresStreak() throws {
        let manager = ProfileManager()
        let cal = Calendar.current
        let now = Date()
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: now)!
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: twoDaysAgo)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: twoDaysAgo)!))
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 25, reason: .brushSession)])

        try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)

        #expect(manager.tokenBalance(for: profile.id) == 0)
        let allEvents = manager.events(for: profile.id)
        #expect(StreakCalculations.isDayComplete(yesterday, events: allEvents, calendar: cal))
        #expect(StreakCalculations.currentStreak(from: allEvents, referenceDate: now, calendar: cal) >= 2)
    }

    @Test func redeemStreakKeeperInsertsTwoStreakKeeperEvents() throws {
        let manager = ProfileManager()
        let cal = Calendar.current
        let now = Date()
        let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: now)!
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: twoDaysAgo)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: twoDaysAgo)!))
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 25, reason: .brushSession)])

        try manager.redeemStreakKeeper(for: profile.id, now: now, calendar: cal)

        let allEvents = manager.events(for: profile.id)
        let yesterdayEvents = allEvents.filter { cal.isDate($0.timestamp, inSameDayAs: yesterday) }
        #expect(yesterdayEvents.count == 2)
        #expect(yesterdayEvents.allSatisfy { $0.isStreakKeeper })
    }
}
