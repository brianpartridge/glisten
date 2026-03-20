//
//  StreakMilestoneCalculations.swift
//  Glisten
//

import Foundation

enum StreakMilestoneCalculations {
    static let milestones = [3, 7, 14, 30]

    struct Milestone: Equatable {
        let days: Int
        let message: String
    }

    static func milestoneToShow(currentStreak: Int, lastCelebratedMilestone: Int) -> Milestone? {
        guard let milestone = milestones.last(where: { currentStreak >= $0 }) else {
            return nil
        }
        guard milestone > lastCelebratedMilestone else {
            return nil
        }
        return Milestone(days: milestone, message: message(for: milestone))
    }

    static func message(for milestone: Int) -> String {
        switch milestone {
        case 3: return "3-day streak! You're building a great habit!"
        case 7: return "A whole week! Incredible brushing!"
        case 14: return "Two weeks strong! Your teeth are so happy!"
        case 30: return "30-day streak! You're a brushing champion!"
        default: return "\(milestone)-day streak!"
        }
    }
}
