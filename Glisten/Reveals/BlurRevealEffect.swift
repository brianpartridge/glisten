//
//  BlurRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

struct BlurRevealEffect: RevealEffect {
    func makeBody(configuration: RevealConfiguration) -> some View {
        let result = RevealEffectCalculations.blur(progress: configuration.progress)
        configuration.filledImage.blur(radius: result.blurRadius)
    }
}
