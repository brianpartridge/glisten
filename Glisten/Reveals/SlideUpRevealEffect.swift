//
//  SlideUpRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

struct SlideUpRevealEffect: RevealEffect {
    func makeBody(configuration: RevealConfiguration) -> some View {
        let result = RevealEffectCalculations.slideUp(
            progress: configuration.progress,
            height: configuration.size.height
        )
        configuration.filledImage.offset(y: result.offsetY)
    }
}
