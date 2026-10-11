//
//  RewardItem.swift
//  Glisten
//

import Foundation

/// Items available for purchase with tokens in the Rewards Shop.
public enum RewardItem: String, CaseIterable, Identifiable, Sendable {
    case streakKeeper

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .streakKeeper: return "Streak Keeper"
        }
    }

    public var description: String {
        switch self {
        case .streakKeeper: return "Fill in a missed day to bring a lost streak back to life."
        }
    }

    public var systemImage: String {
        switch self {
        case .streakKeeper: return "shield.fill"
        }
    }

    public var cost: Int {
        switch self {
        case .streakKeeper: return 50
        }
    }
}
