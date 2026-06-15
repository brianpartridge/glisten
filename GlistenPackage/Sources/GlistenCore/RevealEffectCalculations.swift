//
//  RevealEffectCalculations.swift
//  Glisten
//

import Foundation

public enum RevealEffectCalculations {
    public struct FadeResult {
        public let opacity: Double
    }

    public struct BlurResult {
        public let blurRadius: Double
    }

    public struct PixelateResult {
        public let scale: Double
        public let blurRadius: Double
    }

    public struct ZoomResult {
        public let scale: Double
    }

    public struct SlideResult {
        public let offsetY: Double
    }

    public static func fade(progress: Double) -> FadeResult {
        FadeResult(opacity: progress)
    }

    public static func blur(progress: Double) -> BlurResult {
        BlurResult(blurRadius: (1.0 - progress) * 50.0)
    }

    public static func pixelate(progress: Double) -> PixelateResult {
        let scale = 0.05 + (progress * 0.95)
        let blurRadius = (1.0 - progress) * 3.0
        return PixelateResult(scale: scale, blurRadius: blurRadius)
    }

    public static func zoom(progress: Double) -> ZoomResult {
        ZoomResult(scale: 2.0 - progress)
    }

    public static func slideUp(progress: Double, height: Double) -> SlideResult {
        SlideResult(offsetY: (1.0 - progress) * height)
    }

    public static func slideDown(progress: Double, height: Double) -> SlideResult {
        SlideResult(offsetY: (1.0 - progress) * -height)
    }
}
