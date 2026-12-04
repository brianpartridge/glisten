//
//  ImageRevealStyleTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenLogic

struct ImageRevealStyleTests {

    @Test func rawValues() {
        #expect(ImageRevealStyle.fade.rawValue == "Fade")
        #expect(ImageRevealStyle.blur.rawValue == "Blur")
        #expect(ImageRevealStyle.pixelate.rawValue == "Pixelate")
        #expect(ImageRevealStyle.zoom.rawValue == "Zoom")
        #expect(ImageRevealStyle.slideUp.rawValue == "Slide Up")
        #expect(ImageRevealStyle.slideDown.rawValue == "Slide Down")
        #expect(ImageRevealStyle.bubbles.rawValue == "Bubbles")
        #expect(ImageRevealStyle.flip.rawValue == "Flip")
        #expect(ImageRevealStyle.slidingTiles.rawValue == "Sliding Tiles")
        #expect(ImageRevealStyle.puzzlePieces.rawValue == "Puzzle Pieces")
    }

    @Test func slidingTilesDecodesFromItsStoredValue() throws {
        let decoded = try JSONDecoder().decode(ImageRevealStyle.self, from: Data(#""Sliding Tiles""#.utf8))
        #expect(decoded == .slidingTiles)
        #expect(ImageRevealStyle(rawValue: "Sliding Tiles") == .slidingTiles)
        #expect(ImageRevealStyle.slidingTiles.description.isEmpty == false)
    }

    @Test func puzzlePiecesDecodesFromItsStoredValue() throws {
        let decoded = try JSONDecoder().decode(ImageRevealStyle.self, from: Data(#""Puzzle Pieces""#.utf8))
        #expect(decoded == .puzzlePieces)
        #expect(ImageRevealStyle(rawValue: "Puzzle Pieces") == .puzzlePieces)
        #expect(ImageRevealStyle.puzzlePieces.description.isEmpty == false)
    }

    @Test func codableRoundtrip() throws {
        for style in ImageRevealStyle.allCases {
            let data = try JSONEncoder().encode(style)
            let decoded = try JSONDecoder().decode(ImageRevealStyle.self, from: data)
            #expect(decoded == style)
        }
    }
}
