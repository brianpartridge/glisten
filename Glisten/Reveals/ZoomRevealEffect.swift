//
//  ZoomRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

struct ZoomRevealEffect: RevealEffect {
    func makeBody(configuration: RevealConfiguration) -> some View {
        let result = RevealEffectCalculations.zoom(progress: configuration.progress)
        configuration.filledImage.scaleEffect(result.scale)
    }
}
