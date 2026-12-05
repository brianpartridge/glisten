//
//  ProfileColor.swift
//  Glisten
//
//  Created by Brian Partridge on 11/14/25.
//

import SwiftUI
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

    /// Decodes a NULL column as `.blue`, the color of a new profile.
    ///
    /// The `profiles` column allows NULL, and iCloud sync writes NULL for a record that lacks
    /// the field. One such row must not make each read of the profiles fail. An unknown value
    /// still throws. Issue #91.
    public init(decoder: inout some QueryDecoder) throws {
        guard let rawValue = try decoder.decode(String.self) else {
            self = .blue
            return
        }
        guard let color = Self(rawValue: rawValue) else {
            throw UnknownRawValueError(type: "ProfileColor")
        }
        self = color
    }

    /// Returns the SwiftUI Color for this profile color
    public var color: Color {
        switch self {
        case .blue:
            return Color.blue
        case .purple:
            return Color.purple
        case .pink:
            return Color.pink
        case .red:
            return Color.red
        case .orange:
            return Color.orange
        case .yellow:
            return Color.yellow
        case .green:
            return Color.green
        case .indigo:
            return Color.indigo
        case .mint:
            return Color.mint
        case .cyan:
            return Color.cyan
        }
    }

    /// Display color swatch for the picker
    public var displayColor: Color {
        // These colors are designed to be visible in both light and dark mode
        switch self {
        case .blue:
            return Color(red: 0.0, green: 0.48, blue: 1.0)
        case .purple:
            return Color(red: 0.69, green: 0.32, blue: 0.87)
        case .pink:
            return Color(red: 1.0, green: 0.22, blue: 0.55)
        case .red:
            return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .orange:
            return Color(red: 1.0, green: 0.58, blue: 0.0)
        case .yellow:
            return Color(red: 1.0, green: 0.8, blue: 0.0)
        case .green:
            return Color(red: 0.2, green: 0.78, blue: 0.35)
        case .indigo:
            return Color(red: 0.35, green: 0.34, blue: 0.84)
        case .mint:
            return Color(red: 0.0, green: 0.78, blue: 0.75)
        case .cyan:
            return Color(red: 0.2, green: 0.68, blue: 0.9)
        }
    }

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
