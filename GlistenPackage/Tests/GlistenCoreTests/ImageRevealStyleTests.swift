//
//  ImageRevealStyleTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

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
    }

    @Test func codableRoundtrip() throws {
        for style in ImageRevealStyle.allCases {
            let data = try JSONEncoder().encode(style)
            let decoded = try JSONDecoder().decode(ImageRevealStyle.self, from: data)
            #expect(decoded == style)
        }
    }
}
