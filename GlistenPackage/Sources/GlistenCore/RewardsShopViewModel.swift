//
//  RewardsShopViewModel.swift
//  Glisten
//

import Dependencies
import Foundation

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

    public var state = ViewState()

    private let profileManager: ProfileManager
    private let profileId: UUID
    private let onPurchaseCompleted: ((RewardItem) -> Void)?
    private let onDismiss: (() -> Void)?
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    /// Refreshes on each database change, also a change from iCloud sync. It holds the view
    /// model weakly and ends at deinit.
    @ObservationIgnored nonisolated(unsafe) private var changesTask: Task<Void, Never>?

    public init(
        profileManager: ProfileManager,
        profileId: UUID,
        onPurchaseCompleted: ((RewardItem) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.profileManager = profileManager
        self.profileId = profileId
        self.onPurchaseCompleted = onPurchaseCompleted
        self.onDismiss = onDismiss
        refresh()
        let changes = profileManager.changes()
        changesTask = Task { [weak self] in
            for await _ in changes {
                guard let self else { return }
                self.refresh()
            }
        }
    }

    deinit {
        changesTask?.cancel()
    }

    // MARK: - Actions

    public func viewAppeared() {
        refresh()
    }

    public func itemTapped(_ item: RewardItem) {
        refresh()
        guard let model = state.items.first(where: { $0.item == item }),
              case .available(let summary) = model.availability
        else { return }

        state.confirmation = ViewState.ConfirmationModel(
            item: item,
            title: confirmationTitle(for: item),
            message: "\(summary) This costs \(item.cost) tokens.",
            cost: item.cost,
            balanceAfter: state.tokenBalance - item.cost
        )
    }

    public func confirmPurchase() {
        guard let confirmation = state.confirmation else { return }
        state.confirmation = nil

        do {
            switch confirmation.item {
            case .streakKeeper:
                let opportunity = try profileManager.redeemStreakKeeper(
                    for: profileId,
                    now: now,
                    calendar: calendar
                )
                state.purchaseResult = ViewState.PurchaseResultModel(
                    title: "Streak saved!",
                    message: "Your streak is back to \(opportunity.resultingStreakLength) days."
                )
            }
            refresh()
            onPurchaseCompleted?(confirmation.item)
        } catch RewardError.insufficientTokens {
            state.errorMessage = "Not enough tokens for that yet."
            refresh()
        } catch RewardError.streakKeeperNotEligible {
            state.errorMessage = "There's no streak to save right now."
            refresh()
        } catch {
            state.errorMessage = "Something went wrong. Please try again."
            refresh()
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

    private func refresh() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        state.profileName = profile.name
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.tokenBalance = profileManager.tokenBalance(for: profileId)
        state.items = RewardItem.allCases.map { item in
            ViewState.ItemModel(item: item, availability: availability(for: item, balance: state.tokenBalance))
        }
    }

    private func availability(for item: RewardItem, balance: Int) -> ViewState.Availability {
        switch item {
        case .streakKeeper:
            guard let opportunity = profileManager.streakKeeperOpportunity(
                for: profileId,
                now: now,
                calendar: calendar
            ) else {
                return .unavailable(reason: "No streak to save right now.")
            }
            if balance < item.cost {
                return .unavailable(reason: "Need \(item.cost - balance) more tokens to save your \(opportunity.brokenStreakLength)-day streak.")
            }
            return .available(summary: Self.streakKeeperSummary(for: opportunity, now: now, calendar: calendar))
        }
    }

    private func confirmationTitle(for item: RewardItem) -> String {
        switch item {
        case .streakKeeper:
            let days = profileManager.streakKeeperOpportunity(for: profileId, now: now, calendar: calendar)?
                .brokenStreakLength ?? 0
            return "Save your \(days)-day streak?"
        }
    }

    static func streakKeeperSummary(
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
