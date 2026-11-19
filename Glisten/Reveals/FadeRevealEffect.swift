//
//  FadeRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

struct FadeRevealEffect: RevealEffect {
    func makeBody(configuration: RevealConfiguration) -> some View {
        let result = RevealEffectCalculations.fade(progress: configuration.progress)
        configuration.filledImage.opacity(result.opacity)
    }
}
