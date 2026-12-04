//
//  RewardsShopViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Dependencies
import DependenciesTestSupport
import SQLiteData
@testable import GlistenCore

/// The fixed "now" for the shop tests: 2026-10-11 15:00 UTC.
private let shopNow = testCalendar.date(from: DateComponents(year: 2026, month: 10, day: 11, hour: 15))!

@Suite(.dependencies {
    $0.date.now = shopNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct RewardsShopViewModelTests {
    private let calendar = testCalendar
    private let now = shopNow

    private func makeManager(
        completedDayOffsets: [Int] = [],
        tokens: Int = 0
    ) -> (ProfileManager, Profile) {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday, tintColor: .pink)
        manager.addProfile(profile)
        let today = calendar.startOfDay(for: now)
        for offset in completedDayOffsets {
            let day = calendar.date(byAdding: .day, value: offset, to: today)!
            manager.addEvent(BrushingEvent(
                profileID: profile.id,
                timestamp: calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
            ))
            manager.addEvent(BrushingEvent(
                profileID: profile.id,
                timestamp: calendar.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
            ))
        }
        if tokens > 0 {
            manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: tokens, reason: .brushSession, timestamp: now)])
        }
        return (manager, profile)
    }

    private func makeVM(
        _ manager: ProfileManager,
        _ profile: Profile,
        onPurchaseCompleted: ((RewardPurchase) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) -> RewardsShopViewModel {
        RewardsShopViewModel(
            profileManager: manager,
            profileId: profile.id,
            onPurchaseCompleted: onPurchaseCompleted,
            onDismiss: onDismiss
        )
    }

    // MARK: - State

    @Test func stateReflectsProfileAndCatalog() {
        let (manager, profile) = makeManager(tokens: 7)
        let vm = makeVM(manager, profile)
        #expect(vm.state.profileName == "Emma")
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
        #expect(vm.state.tokenBalance == 7)
        #expect(vm.state.items.map(\.item) == RewardItem.allCases)
    }

    @Test func streakKeeperUnavailableWithoutBrokenStreak() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-2, -1], tokens: 100)
        let vm = makeVM(manager, profile)
        let item = try #require(vm.state.items.first)
        #expect(item.isPurchasable == false)
        #expect(item.availability == .unavailable(reason: "No streak to save right now."))
    }

    @Test func streakKeeperUnavailableWithInsufficientTokensMentionsShortfall() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 30)
        let vm = makeVM(manager, profile)
        let item = try #require(vm.state.items.first)
        #expect(item.isPurchasable == false)
        #expect(item.availability == .unavailable(reason: "Need 20 more tokens to save your 3-day streak."))
    }

    @Test func streakKeeperAvailableDescribesOpportunity() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 50)
        let vm = makeVM(manager, profile)
        let item = try #require(vm.state.items.first)
        #expect(item.isPurchasable)
        guard case .available(let summary) = item.availability else {
            Issue.record("Expected available")
            return
        }
        #expect(summary == "Save your 3-day streak by adding 2 brushes for yesterday.")
    }

    @Test func summaryNamesAnOlderGapDayWithItsDate() throws {
        // Today and yesterday count, so the current run is 2 days and the gap is 2 days ago.
        let (manager, profile) = makeManager(completedDayOffsets: [-5, -4, -3, -1, 0], tokens: 50)
        let vm = makeVM(manager, profile)
        guard case .available(let summary) = try #require(vm.state.items.first).availability else {
            Issue.record("Expected available")
            return
        }
        #expect(summary == "Save your 3-day streak by adding 2 brushes on Oct 9, 2026.")
    }

    @Test func summaryUsesSingularForOneBrush() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 50)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))!
        manager.addEvent(BrushingEvent(
            profileID: profile.id,
            timestamp: calendar.date(bySettingHour: 9, minute: 0, second: 0, of: yesterday)!
        ))
        let vm = makeVM(manager, profile)
        guard case .available(let summary) = try #require(vm.state.items.first).availability else {
            Issue.record("Expected available")
            return
        }
        #expect(summary == "Save your 3-day streak by adding 1 brush for yesterday.")
    }

    // MARK: - Confirmation

    @Test func itemTappedWhenUnavailableDoesNothing() {
        let (manager, profile) = makeManager(tokens: 100)
        let vm = makeVM(manager, profile)
        vm.itemTapped(.streakKeeper)
        #expect(vm.state.confirmation == nil)
    }

    @Test func itemTappedWhenAvailableShowsConfirmation() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        let vm = makeVM(manager, profile)
        vm.itemTapped(.streakKeeper)
        let confirmation = try #require(vm.state.confirmation)
        #expect(confirmation.item == .streakKeeper)
        #expect(confirmation.title == "Save your 3-day streak?")
        #expect(confirmation.cost == 50)
        #expect(confirmation.balanceAfter == 10)
        #expect(
            confirmation.message == "Save your 3-day streak by adding 2 brushes for yesterday. This costs 50 tokens."
        )
    }

    @Test func cancelConfirmationClearsIt() {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        let vm = makeVM(manager, profile)
        vm.itemTapped(.streakKeeper)
        vm.cancelConfirmation()
        #expect(vm.state.confirmation == nil)
        #expect(manager.tokenBalance(for: profile.id) == 60)
    }

    // MARK: - Purchase

    @Test func confirmPurchaseRedeemsAndReportsResult() async throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        var purchased: [RewardItem] = []
        let vm = makeVM(manager, profile, onPurchaseCompleted: { purchased.append($0.item) })

        vm.itemTapped(.streakKeeper)
        vm.confirmPurchase()
        try await vm.$activity.load()

        #expect(vm.state.confirmation == nil)
        #expect(vm.state.tokenBalance == 10)
        #expect(vm.state.purchaseResult == .init(title: "Streak saved!", message: "Your streak is back to 4 days."))
        #expect(vm.state.errorMessage == nil)
        #expect(purchased == [.streakKeeper])
        #expect(StreakCalculations.currentStreak(from: manager.events(for: profile.id), referenceDate: now, calendar: calendar) == 4)
        // Item is no longer purchasable.
        #expect(vm.state.items.first?.isPurchasable == false)
    }

    @Test func confirmPurchaseWithoutConfirmationDoesNothing() {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        let vm = makeVM(manager, profile)
        vm.confirmPurchase()
        #expect(vm.state.purchaseResult == nil)
        #expect(manager.tokenBalance(for: profile.id) == 60)
    }

    @Test func purchaseFailsGracefullyWhenTokensSpentElsewhere() async throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        var purchased: [RewardItem] = []
        let vm = makeVM(manager, profile, onPurchaseCompleted: { purchased.append($0.item) })
        vm.itemTapped(.streakKeeper)
        // Balance drops after confirmation was shown.
        manager.addLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: -40,
            reason: .streakKeeperRedemption,
            timestamp: testNow
        )])

        vm.confirmPurchase()

        #expect(vm.state.errorMessage == "Not enough tokens for that yet.")
        #expect(vm.state.purchaseResult == nil)
        #expect(purchased.isEmpty)
        try await vm.$activity.load()
        #expect(vm.state.tokenBalance == 20)
        vm.errorDismissed()
        #expect(vm.state.errorMessage == nil)
    }

    @Test func purchaseFailsGracefullyWhenStreakNoLongerBroken() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        let vm = makeVM(manager, profile)
        vm.itemTapped(.streakKeeper)
        // Yesterday gets filled in by hand before confirming.
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))!
        manager.addEvent(BrushingEvent(
            profileID: profile.id,
            timestamp: calendar.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!
        ))
        manager.addEvent(BrushingEvent(
            profileID: profile.id,
            timestamp: calendar.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!
        ))

        vm.confirmPurchase()

        #expect(vm.state.errorMessage == "There's no streak to save right now.")
        #expect(vm.state.tokenBalance == 60)
    }

    @Test func purchaseResultDismissedClearsIt() {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        let vm = makeVM(manager, profile)
        vm.itemTapped(.streakKeeper)
        vm.confirmPurchase()
        vm.purchaseResultDismissed()
        #expect(vm.state.purchaseResult == nil)
    }

    @Test func doneTappedCallsDismiss() {
        let (manager, profile) = makeManager()
        var dismissed = false
        let vm = makeVM(manager, profile, onDismiss: { dismissed = true })
        vm.doneTapped()
        #expect(dismissed)
    }

    // MARK: - Fetch

    /// A brush from another writer fills the gap day, so the Streak Keeper is no longer
    /// available. The profile does not change.
    @Test func brushWithoutProfileChangeUpdatesTheAvailability() async throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        let vm = makeVM(manager, profile)
        let profilesBefore = manager.profiles
        #expect(vm.state.items.first?.isPurchasable == true)

        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))!
        @Dependency(\.defaultDatabase) var database
        try await database.write { db in
            for hour in [8, 20] {
                try BrushingEvent.insert {
                    ($0.id, $0.profileID, $0.timestamp)
                } values: {
                    (UUID(), profile.id, calendar.date(bySettingHour: hour, minute: 0, second: 0, of: yesterday)!)
                }
                .execute(db)
            }
        }
        try await vm.$activity.load()

        #expect(manager.profiles == profilesBefore)
        #expect(vm.state.items.first?.availability == .unavailable(reason: "No streak to save right now."))
    }

    @Test func ledgerDeleteUpdatesTheBalance() async throws {
        let (manager, profile) = makeManager(tokens: 7)
        let vm = makeVM(manager, profile)
        #expect(vm.state.tokenBalance == 7)

        @Dependency(\.defaultDatabase) var database
        try await database.write { db in
            try TokenLedgerEntry.where { $0.profileID.eq(profile.id) }.delete().execute(db)
        }
        try await vm.$activity.load()

        #expect(vm.state.tokenBalance == 0)
    }

    /// The balance updates with no call to `load()`. This is the path that a view uses.
    @Test(.timeLimit(.minutes(1)))
    func balanceObservesALedgerEntryFromAnotherWriter() async throws {
        let (manager, profile) = makeManager()
        let vm = makeVM(manager, profile)

        @Dependency(\.defaultDatabase) var database
        try await database.write { db in
            try TokenLedgerEntry.insert {
                TokenLedgerEntry(profileID: profile.id, amount: 4, reason: .brushSession, timestamp: now)
            }
            .execute(db)
        }

        for await balance in Observations({ vm.state.tokenBalance }) where balance == 4 {
            break
        }
        #expect(vm.state.tokenBalance == 4)
    }
}
