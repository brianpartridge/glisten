//
//  BrushingCalculations.swift
//  Glisten
//

import Foundation

public enum BrushingCalculations {
    /// The progress percentages that play a milestone sound. The floating control draws a tick at each.
    public static let milestonePercents = [25, 50, 75]

    /// Returns brushing progress from 0.0 to 1.0 based on the current state.
    public static func brushingProgress(state: BrushingState, brushingDuration: TimeInterval) -> Double {
        switch state {
        case .brushing(let elapsed):
            return min(1.0, elapsed / brushingDuration)
        case .completed:
            return 1.0
        default:
            return 0.0
        }
    }

    /// Formats a time interval as "M:SS".
    public static func formatTime(_ timeInterval: TimeInterval) -> String {
        let minutes = Int(timeInterval) / 60
        let seconds = Int(timeInterval) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Returns the set of milestone percentages (25, 50, 75) newly reached.
    public static func newMilestones(elapsed: TimeInterval, brushingDuration: TimeInterval, alreadyReached: Set<Int>) -> Set<Int> {
        let progress = elapsed / brushingDuration
        var new = Set<Int>()
        for milestone in milestonePercents {
            if progress >= Double(milestone) / 100.0 && !alreadyReached.contains(milestone) {
                new.insert(milestone)
            }
        }
        return new
    }
}
