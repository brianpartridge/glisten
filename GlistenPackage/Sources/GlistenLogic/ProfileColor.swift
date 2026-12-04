//
//  ProfileColor.swift
//  Glisten
//
//  Created by Brian Partridge on 11/14/25.
//

import Foundation
import StructuredQueries

/// Predefined color palette for profile customization
public enum ProfileColor: String, Codable, CaseIterable, Identifiable, Sendable, QueryBindable {
    case blue = "Blue"
    case purple = "Purple"
    case pink = "Pink"
    case red = "Red"
    case orange = "Orange"
    case yellow = "Yellow"
    case green = "Green"
    case indigo = "Indigo"
    case mint = "Mint"
    case cyan = "Cyan"

    public var id: String { rawValue }

    /// Emoji that represents the color (for fun visual identification)
    public var emoji: String {
        switch self {
        case .blue:
            return "💙"
        case .purple:
            return "💜"
        case .pink:
            return "💗"
        case .red:
            return "❤️"
        case .orange:
            return "🧡"
        case .yellow:
            return "💛"
        case .green:
            return "💚"
        case .indigo:
            return "💙"
        case .mint:
            return "🩵"
        case .cyan:
            return "💙"
        }
    }
}
