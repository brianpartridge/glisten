//
//  BubblesRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// Bubbles cover a blurred photo and pop one by one while the blur clears.
///
/// The layout comes from `BubbleRevealLayout(size:seed:)`. Each bubble's look comes from
/// `BubbleRevealLayout.phase(of:progress:duration:)`. The effect keeps no state.
///
/// Cadence is `.everyFrame`. A pop lasts 0.3 s, which is 3 ticks at 10 Hz, so a `.tick` pop jumps.
/// To keep each frame cheap, gone bubbles are not drawn, and each bubble is an `Equatable` view,
/// so SwiftUI skips the body of every bubble that has not started or is not in its pop.
struct BubblesRevealEffect: RevealEffect {
    var cadence: RevealCadence { .everyFrame }

    func makeBody(configuration: RevealConfiguration) -> some View {
        let blur = RevealEffectCalculations.bubbles(progress: configuration.progress)
        // Building the layout is a few hundred random numbers. That is cheaper than a cache.
        let layout = BubbleRevealLayout(size: configuration.size, seed: configuration.seed)
        let bubbles = layout.bubbles.compactMap { bubble in
            BubbleView(bubble: bubble, progress: configuration.progress, duration: configuration.duration)
        }

        ZStack {
            configuration.filledImage.blur(radius: blur.blurRadius)
            ZStack {
                ForEach(bubbles) { bubble in
                    bubble.equatable()
                }
            }
            .frame(width: configuration.size.width, height: configuration.size.height)
            .allowsHitTesting(false)
        }
    }
}

/// One bubble at one phase. Its inputs are all `Equatable` values, so an unchanged bubble
/// costs no body evaluation.
private struct BubbleView: View, Equatable, Identifiable {
    let id: Int
    let centerX: Double
    let centerY: Double
    let diameter: Double
    let phase: BubbleRevealLayout.Phase

    /// `nil` when the bubble is gone.
    init?(bubble: BubbleRevealLayout.Bubble, progress: Double, duration: TimeInterval) {
        let phase = BubbleRevealLayout.phase(of: bubble, progress: progress, duration: duration)
        guard !phase.isGone else { return nil }
        id = bubble.id
        centerX = bubble.centerX
        centerY = bubble.centerY
        diameter = bubble.diameter
        self.phase = phase
    }

    var body: some View {
        Text("🫧")
            .font(.system(size: diameter))
            .scaleEffect(phase.scale)
            .opacity(phase.opacity)
            .position(x: centerX, y: centerY)
    }
}
