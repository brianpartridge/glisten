//
//  GridCalculationsTests.swift
//  GlistenTests
//

import Testing
@testable import Glisten

struct GridCalculationsTests {

    @Test func squareAspectRatio() {
        let (cols, rows) = GridCalculations.gridDimensions(totalTiles: 100, aspectRatio: 1.0)
        #expect(cols == 10)
        #expect(rows == 10)
    }

    @Test func landscapeAspectRatio() {
        // 2:1 landscape with 120 tiles
        let (cols, rows) = GridCalculations.gridDimensions(totalTiles: 120, aspectRatio: 2.0)
        // idealRows = sqrt(120/2) ≈ 7.7 → 8, cols = round(120/8) = 15
        #expect(cols == 15)
        #expect(rows == 8)
    }

    @Test func portraitAspectRatio() {
        // 0.5:1 portrait with 120 tiles
        let (cols, rows) = GridCalculations.gridDimensions(totalTiles: 120, aspectRatio: 0.5)
        // idealRows = sqrt(120/0.5) ≈ 15.5 → 15 (round), cols = round(120/15) = 8 (round)
        let total = cols * rows
        // Just verify reasonable grid
        #expect(cols >= 1)
        #expect(rows >= 1)
        #expect(rows > cols) // portrait should have more rows than columns
    }

    @Test func minimumTiles() {
        let (cols, rows) = GridCalculations.gridDimensions(totalTiles: 1, aspectRatio: 1.0)
        #expect(cols == 1)
        #expect(rows == 1)
    }

    @Test func phonePortraitFiveTiles() {
        // Typical phone portrait: ~9:19.5 ≈ 0.46
        let (cols, rows) = GridCalculations.gridDimensions(totalTiles: 5, aspectRatio: 0.46)
        #expect(cols >= 1)
        #expect(rows >= 1)
    }

    @Test func phonePortrait120Tiles() {
        let (cols, rows) = GridCalculations.gridDimensions(totalTiles: 120, aspectRatio: 0.46)
        #expect(cols >= 1)
        #expect(rows >= 1)
        #expect(rows > cols) // Portrait should have more rows
    }
}
