//
//  CompletionTone+Color.swift
//  Glisten
//

import GlistenCore
import SwiftUI

extension BrushingActivityViewModel.ViewState.CompletionTone {
    /// The icon color of a line on the brushing completion card.
    var color: Color {
        switch self {
        case .token: .yellow
        case .dayComplete: .green
        case .streak: .orange
        }
    }
}
