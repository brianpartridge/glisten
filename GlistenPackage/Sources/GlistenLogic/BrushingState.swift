//
//  BrushingState.swift
//  Glisten
//

import Foundation

public enum BrushingState: Equatable, Sendable {
    case none
    case countdown(remaining: Int)
    case brushing(elapsed: TimeInterval)
    case completed
}
