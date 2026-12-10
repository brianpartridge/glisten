//
//  RevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// Everything a reveal needs for one frame.
struct RevealConfiguration {
    /// The photo, decoded one time by the host.
    let image: Image
    /// The area to fill.
    let size: CGSize
    /// A value from 0 to 1. This is the only source of time for a reveal.
    let progress: Double
    /// The full brush length, used to convert seconds to progress.
    let duration: TimeInterval
    /// A value that is constant for one brush session.
    let seed: UInt64
}

extension RevealConfiguration {
    /// The image, scaled to fill `size` and clipped to it.
    var filledImage: some View {
        image
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}

/// How often the host must give a reveal a new progress value.
enum RevealCadence {
    /// The brush timer rate (10 Hz).
    case tick
    /// The display rate.
    case everyFrame
}

/// One reveal style.
///
/// Contract:
/// - At `progress == 0` the image is fully hidden. At `progress == 1` the image is fully visible
///   and all motion is complete.
/// - The same configuration always gives the same output.
/// - `@State` is permitted only as a cache of values derived from the configuration.
@MainActor
protocol RevealEffect {
    associatedtype Body: View

    /// How often the host must give a new progress value.
    var cadence: RevealCadence { get }

    @ViewBuilder func makeBody(configuration: RevealConfiguration) -> Body
}

extension RevealEffect {
    var cadence: RevealCadence { .tick }
}

// MARK: - Registry

extension ImageRevealStyle {
    /// The effect for this style. This is the only `switch` on the style in the reveal code.
    /// A style of a newer app version shows the effect of `ImageRevealStyle.fallback`.
    @MainActor var effect: any RevealEffect {
        switch resolved {
        case .fade: FadeRevealEffect()
        case .blur: BlurRevealEffect()
        case .pixelate: PixelateRevealEffect()
        case .zoom: ZoomRevealEffect()
        case .slideUp: SlideUpRevealEffect()
        case .slideDown: SlideDownRevealEffect()
        case .bubbles: BubblesRevealEffect()
        case .flip: FlipRevealEffect()
        case .slidingTiles: SlidingTileRevealEffect()
        case .puzzlePieces: PuzzlePieceRevealEffect()
        case .unknown: BubblesRevealEffect()
        }
    }
}

// MARK: - Host view

/// Draws the effect for a style with one configuration.
struct RevealView: View {
    let style: ImageRevealStyle
    let configuration: RevealConfiguration

    var body: some View {
        body(for: style.effect)
    }

    private func body(for effect: some RevealEffect) -> AnyView {
        AnyView(effect.makeBody(configuration: configuration))
    }
}
