//
//  PixelateRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

struct PixelateRevealEffect: RevealEffect {
    func makeBody(configuration: RevealConfiguration) -> some View {
        let result = RevealEffectCalculations.pixelate(progress: configuration.progress)
        configuration.filledImage
            .scaleEffect(result.scale, anchor: .center)
            .blur(radius: result.blurRadius)
    }
}
