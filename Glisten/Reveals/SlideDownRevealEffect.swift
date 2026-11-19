//
//  SlideDownRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

struct SlideDownRevealEffect: RevealEffect {
    func makeBody(configuration: RevealConfiguration) -> some View {
        let result = RevealEffectCalculations.slideDown(
            progress: configuration.progress,
            height: configuration.size.height
        )
        configuration.filledImage.offset(y: result.offsetY)
    }
}
