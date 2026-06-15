//
//  StreakMilestoneCalculations.swift
//  Glisten
//

import Foundation

public enum StreakMilestoneCalculations {
    public static let milestones = [3, 7, 14, 30]

    public struct Milestone: Equatable {
        public let days: Int
        public let message: String
    }

    public static func milestoneToShow(currentStreak: Int, lastCelebratedMilestone: Int) -> Milestone? {
        guard let milestone = milestones.last(where: { currentStreak >= $0 }) else {
            return nil
        }
        guard milestone > lastCelebratedMilestone else {
            return nil
        }
        return Milestone(days: milestone, message: message(for: milestone))
    }

    public static func message(for milestone: Int) -> String {
        switch milestone {
        case 3: return "3-day streak! You're building a great habit!"
        case 7: return "A whole week! Incredible brushing!"
        case 14: return "Two weeks strong! Your teeth are so happy!"
        case 30: return "30-day streak! You're a brushing champion!"
        default: return "\(milestone)-day streak!"
        }
    }
}
