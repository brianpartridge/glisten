//
//  ProfileColor+SwiftUI.swift
//  Glisten
//
//  The SwiftUI colors of `ProfileColor`. The enum is in GlistenLogic, which does not import
//  SwiftUI, so it builds on Linux.
//

import GlistenLogic
import SwiftUI

extension ProfileColor {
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
}
