//
//  BrushingControlStyle.swift
//  Glisten
//

import Foundation

/// The playback controls on the brushing screen.
///
/// Only the debug menu can select `.floating`. All other builds use `.legacy`.
public enum BrushingControlStyle: String, CaseIterable, Equatable, Sendable {
    /// The bar at the bottom with a progress line, the elapsed and remaining time, and a pause button.
    case legacy = "Legacy"
    /// A round glass pause button with a progress ring. The user can drag it to a corner.
    case floating = "Floating"

    public var title: String { rawValue }
}
