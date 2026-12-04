//
//  CompletionSummaryItems.swift
//  Glisten
//

import Foundation

extension BrushingActivityViewModel.ViewState.CompletionSummaryItem {
    /// The lines of the completion card after a saved brush: tokens, day complete, and streak.
    static func items(
        tokensEarned: Int,
        isDayComplete: Bool,
        streakMessage: String?
    ) -> [Self] {
        var items: [Self] = []
        if tokensEarned > 0 {
            items.append(.init(
                id: "tokens",
                text: "+\(tokensEarned) token\(tokensEarned == 1 ? "" : "s")",
                systemImage: "circle.hexagongrid.fill",
                tone: .token
            ))
        }
        if isDayComplete {
            items.append(.init(
                id: "dayComplete",
                text: "Day complete!",
                systemImage: "checkmark.circle.fill",
                tone: .dayComplete
            ))
        }
        if let streakMessage {
            items.append(.init(
                id: "streak",
                text: streakMessage,
                systemImage: "flame.fill",
                tone: .streak
            ))
        }
        return items
    }
}
