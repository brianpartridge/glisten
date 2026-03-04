//
//  RevealEffectCalculations.swift
//  Glisten
//

import Foundation

enum RevealEffectCalculations {
    struct FadeResult {
        let opacity: Double
    }

    struct BlurResult {
        let blurRadius: Double
    }

    struct PixelateResult {
        let scale: Double
        let blurRadius: Double
    }

    struct ZoomResult {
        let scale: Double
    }

    struct SlideResult {
        let offsetY: Double
    }

    static func fade(progress: Double) -> FadeResult {
        FadeResult(opacity: progress)
    }

    static func blur(progress: Double) -> BlurResult {
        BlurResult(blurRadius: (1.0 - progress) * 50.0)
    }

    static func pixelate(progress: Double) -> PixelateResult {
        let scale = 0.05 + (progress * 0.95)
        let blurRadius = (1.0 - progress) * 3.0
        return PixelateResult(scale: scale, blurRadius: blurRadius)
    }

    static func zoom(progress: Double) -> ZoomResult {
        ZoomResult(scale: 2.0 - progress)
    }

    static func slideUp(progress: Double, height: Double) -> SlideResult {
        SlideResult(offsetY: (1.0 - progress) * height)
    }

    static func slideDown(progress: Double, height: Double) -> SlideResult {
        SlideResult(offsetY: (1.0 - progress) * -height)
    }
}
