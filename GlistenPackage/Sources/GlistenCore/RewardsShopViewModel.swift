//
//  RewardsShopViewModel.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

@MainActor @Observable
public final class RewardsShopViewModel {
    public struct ViewState: Equatable, Sendable {
        public enum Availability: Equatable, Sendable {
            /// The item can be purchased. `summary` is a short line describing what it does right now.
            case available(summary: String)
            /// The item cannot be purchased. `reason` explains why.
            case unavailable(reason: String)
        }

        public struct ItemModel: Equatable, Sendable, Identifiable {
            public let item: RewardItem
            public let availability: Availability

            public var id: RewardItem { item }
            public var title: String { item.title }
            public var description: String { item.description }
            public var systemImage: String { item.systemImage }
            public var cost: Int { item.cost }
            public var isPurchasable: Bool {
                if case .available = availability { return true }
                return false
            }

            public init(item: RewardItem, availability: Availability) {
                self.item = item
                self.availability = availability
            }
        }

        public struct ConfirmationModel: Equatable, Sendable {
            public let item: RewardItem
            public let title: String
            public let message: String
            public let cost: Int
            public let balanceAfter: Int

            public init(item: RewardItem, title: String, message: String, cost: Int, balanceAfter: Int) {
                self.item = item
                self.title = title
                self.message = message
                self.cost = cost
                self.balanceAfter = balanceAfter
            }
        }

        public struct PurchaseResultModel: Equatable, Sendable {
            public let title: String
            public let message: String

            public init(title: String, message: String) {
                self.title = title
                self.message = message
            }
        }

        public var profileName: String = ""
        public var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        public var tokenBalance: Int = 0
        public var items: [ItemModel] = []
        public var confirmation: ConfirmationModel?
        public var purchaseResult: PurchaseResultModel?
        public var errorMessage: String?

        public init() {}
    }

    /// The screen state. The balance and the items are computed from the observed fetch, so
    /// they update on each committed change, also a change from iCloud sync. The other
    /// values, for example the confirmation, are stored.
    public var state: ViewState {
        get {
            var state = storedState
            summary?.apply(to: &state)
            return state
        }
        set { storedState = newValue }
    }

    private let profileId: UUID
    private let onPurchaseCompleted: ((RewardPurchase) -> Void)?
    private let onDismiss: (() -> Void)?
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    @ObservationIgnored @Dependency(\.glistenLog) private var log
    /// The profile, its events, and its token balance. The fetch observes the three tables.
    @ObservationIgnored @Fetch var activity: ProfileActivityRequest.Value
    private var storedState = ViewState()
    @ObservationIgnored private var summaryCache: (key: SummaryKey, summary: Summary)?

    public init(
        profileId: UUID,
        onPurchaseCompleted: ((RewardPurchase) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.profileId = profileId
        self.onPurchaseCompleted = onPurchaseCompleted
        self.onDismiss = onDismiss
        _activity = Fetch(wrappedValue: ProfileActivityRequest.Value(), ProfileActivityRequest(profileID: profileId))
    }

    // MARK: - Actions

    public func itemTapped(_ item: RewardItem) {
        guard let shop = summary,
              let model = shop.items.first(where: { $0.item == item }),
              case .available(let itemSummary) = model.availability
        else { return }

        state.confirmation = ViewState.ConfirmationModel(
            item: item,
            title: Self.confirmationTitle(for: item, opportunity: shop.streakKeeperOpportunity),
            message: "\(itemSummary) This costs \(item.cost) tokens.",
            cost: item.cost,
            balanceAfter: shop.tokenBalance - item.cost
        )
    }

    /// Buys the confirmed item in one write transaction, for example
    /// `StreakKeeperWrites.redeem`, then shows the result and calls `onPurchaseCompleted`. A
    /// `RewardError` or another error writes nothing and shows an error message.
    public func confirmPurchase() {
        guard let confirmation = state.confirmation else { return }
        state.confirmation = nil

        do {
            let purchase: RewardPurchase
            switch confirmation.item {
            case .streakKeeper:
                let (profileId, now, calendar, log) = (profileId, now, calendar, log)
                let redemption = try database.write { db in
                    try StreakKeeperWrites.redeem(for: profileId, now: now, calendar: calendar, log: log, in: db)
                }
                state.purchaseResult = ViewState.PurchaseResultModel(
                    title: "Streak saved!",
                    message: "Your streak is back to \(redemption.opportunity.resultingStreakLength) days."
                )
                purchase = .streakKeeper(redemption)
            }
            onPurchaseCompleted?(purchase)
        } catch RewardError.insufficientTokens {
            state.errorMessage = "Not enough tokens for that yet."
        } catch RewardError.streakKeeperNotEligible {
            state.errorMessage = "There's no streak to save right now."
        } catch {
            state.errorMessage = "Something went wrong. Please try again."
        }
    }

    public func cancelConfirmation() {
        state.confirmation = nil
    }

    public func purchaseResultDismissed() {
        state.purchaseResult = nil
    }

    public func errorDismissed() {
        state.errorMessage = nil
    }

    public func doneTapped() {
        onDismiss?()
    }

    // MARK: - Private

    private struct SummaryKey: Equatable {
        let activity: ProfileActivityRequest.Value
        let day: Date
    }

    /// The summary of the fetched value for today. When the profile is not in the database,
    /// it keeps the last summary.
    private var summary: Summary? {
        let now = self.now
        let key = SummaryKey(activity: activity, day: calendar.startOfDay(for: now))
        if let summaryCache, summaryCache.key == key {
            return summaryCache.summary
        }
        guard let profile = key.activity.profile else { return summaryCache?.summary }
        let summary = Self.summary(
            profile: profile,
            events: key.activity.events,
            tokenBalance: key.activity.tokenBalance,
            now: now,
            calendar: calendar
        )
        summaryCache = (key, summary)
        return summary
    }

    nonisolated static func availability(
        for item: RewardItem,
        balance: Int,
        opportunity: StreakKeeperCalculations.Opportunity?,
        now: Date,
        calendar: Calendar
    ) -> ViewState.Availability {
        switch item {
        case .streakKeeper:
            guard let opportunity else {
                return .unavailable(reason: "No streak to save right now.")
            }
            if balance < item.cost {
                // A user-facing string stays on one line, so a search finds it.
                // swiftlint:disable:next line_length
                return .unavailable(reason: "Need \(item.cost - balance) more tokens to save your \(opportunity.brokenStreakLength)-day streak.")
            }
            return .available(summary: streakKeeperSummary(for: opportunity, now: now, calendar: calendar))
        }
    }

    nonisolated static func confirmationTitle(
        for item: RewardItem,
        opportunity: StreakKeeperCalculations.Opportunity?
    ) -> String {
        switch item {
        case .streakKeeper:
            return "Save your \(opportunity?.brokenStreakLength ?? 0)-day streak?"
        }
    }

    nonisolated static func streakKeeperSummary(
        for opportunity: StreakKeeperCalculations.Opportunity,
        now: Date,
        calendar: Calendar
    ) -> String {
        let dayPhrase = RelativeDayCalculations.dayPhrase(
            for: opportunity.gapDay, now: now, calendar: calendar
        )
        let brushes = opportunity.syntheticEventsNeeded == 1 ? "1 brush" : "\(opportunity.syntheticEventsNeeded) brushes"
        return "Save your \(opportunity.brokenStreakLength)-day streak by adding \(brushes) \(dayPhrase)."
    }
}

// MARK: - Summary

extension RewardsShopViewModel {
    /// The state that comes from the database, computed from one fetched value.
    struct Summary: Equatable, Sendable {
        var profileName: String
        var profileTintColorRawValue: String
        var tokenBalance: Int
        var items: [ViewState.ItemModel]
        var streakKeeperOpportunity: StreakKeeperCalculations.Opportunity?

        func apply(to state: inout ViewState) {
            state.profileName = profileName
            state.profileTintColorRawValue = profileTintColorRawValue
            state.tokenBalance = tokenBalance
            state.items = items
        }
    }

    /// Computes the shop from the fetched profile, its events, and its token balance.
    nonisolated static func summary(
        profile: Profile,
        events: [BrushingEvent],
        tokenBalance: Int,
        now: Date,
        calendar: Calendar
    ) -> Summary {
        let opportunity = StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar)
        return Summary(
            profileName: profile.name,
            profileTintColorRawValue: profile.tintColor.rawValue,
            tokenBalance: tokenBalance,
            items: RewardItem.allCases.map { item in
                ViewState.ItemModel(
                    item: item,
                    availability: availability(
                        for: item,
                        balance: tokenBalance,
                        opportunity: opportunity,
                        now: now,
                        calendar: calendar
                    )
                )
            },
            streakKeeperOpportunity: opportunity
        )
    }
}

/// A completed purchase, with what the purchase changed.
public enum RewardPurchase: Equatable, Sendable {
    /// The Streak Keeper repaired this gap. The redemption comes from the redeem transaction,
    /// so it is the gap that the purchase filled and the state after the purchase, not an
    /// older snapshot.
    case streakKeeper(StreakKeeperWrites.Redemption)

    public var item: RewardItem {
        switch self {
        case .streakKeeper: .streakKeeper
        }
    }
}
