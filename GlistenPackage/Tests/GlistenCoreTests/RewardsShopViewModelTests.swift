//
//  RewardsShopViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies { try $0.bootstrapDatabase() })
@MainActor
struct RewardsShopViewModelTests {
    private let calendar = testCalendar
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 11, hour: 15))!
    }

    private func makeManager(
        completedDayOffsets: [Int] = [],
        tokens: Int = 0
    ) -> (ProfileManager, Profile) {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", tintColor: .pink)
        manager.addProfile(profile)
        let today = calendar.startOfDay(for: now)
        for offset in completedDayOffsets {
            let day = calendar.date(byAdding: .day, value: offset, to: today)!
            manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day)!))
            manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: calendar.date(bySettingHour: 20, minute: 0, second: 0, of: day)!))
        }
        if tokens > 0 {
            manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: tokens, reason: .brushSession)])
        }
        return (manager, profile)
    }

    private func makeVM(
        _ manager: ProfileManager,
        _ profile: Profile,
        onPurchaseCompleted: ((RewardItem) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) -> RewardsShopViewModel {
        RewardsShopViewModel(
            profileManager: manager,
            profileId: profile.id,
            onPurchaseCompleted: onPurchaseCompleted,
            onDismiss: onDismiss,
            now: { [now] in now },
            calendar: calendar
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
        #expect(summary == "Save your 3-day streak by adding 2 brushes on Yesterday.")
    }

    @Test func relativeDayNameUsesInjectedNowAndCalendar() {
        let today = calendar.date(bySettingHour: 1, minute: 0, second: 0, of: now)!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let older = calendar.date(byAdding: .day, value: -3, to: today)!
        #expect(RewardsShopViewModel.relativeDayName(for: today, now: now, calendar: calendar) == "Today")
        #expect(RewardsShopViewModel.relativeDayName(for: yesterday, now: now, calendar: calendar) == "Yesterday")
        #expect(RewardsShopViewModel.relativeDayName(for: older, now: now, calendar: calendar) == "Oct 8, 2026")
    }

    @Test func summaryUsesSingularForOneBrush() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 50)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))!
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: calendar.date(bySettingHour: 9, minute: 0, second: 0, of: yesterday)!))
        let vm = makeVM(manager, profile)
        guard case .available(let summary) = try #require(vm.state.items.first).availability else {
            Issue.record("Expected available")
            return
        }
        #expect(summary.contains("adding 1 brush on"))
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
        #expect(confirmation.message.hasSuffix("This costs 50 tokens."))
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

    @Test func confirmPurchaseRedeemsAndReportsResult() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        var purchased: [RewardItem] = []
        let vm = makeVM(manager, profile, onPurchaseCompleted: { purchased.append($0) })

        vm.itemTapped(.streakKeeper)
        vm.confirmPurchase()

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

    @Test func purchaseFailsGracefullyWhenTokensSpentElsewhere() throws {
        let (manager, profile) = makeManager(completedDayOffsets: [-4, -3, -2], tokens: 60)
        var purchased: [RewardItem] = []
        let vm = makeVM(manager, profile, onPurchaseCompleted: { purchased.append($0) })
        vm.itemTapped(.streakKeeper)
        // Balance drops after confirmation was shown.
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: -40, reason: .streakKeeperRedemption)])

        vm.confirmPurchase()

        #expect(vm.state.errorMessage == "Not enough tokens for that yet.")
        #expect(vm.state.purchaseResult == nil)
        #expect(purchased.isEmpty)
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
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: calendar.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!))
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: calendar.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!))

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
}
