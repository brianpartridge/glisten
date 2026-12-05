//
//  ParallaxCalculations.swift
//  GlistenCore
//

import CoreGraphics
import Foundation

/// How far the viewer looks at the screen from the side, on each axis.
///
/// Each value is in -1...1. 0 is a straight look. The app gets the value from the
/// viewer offset of a `UIMotionEffect`, so the system smooths it. The values have no unit,
/// so a shader background can use the same tilt.
public struct ParallaxTilt: Equatable, Sendable {
    /// The horizontal tilt, in -1...1.
    public let x: Double
    /// The vertical tilt, in -1...1.
    public let y: Double

    /// Clamps each value to -1...1. A value that is not finite becomes 0.
    public init(x: Double, y: Double) {
        self.x = Self.clamped(x)
        self.y = Self.clamped(y)
    }

    public static let zero = ParallaxTilt(x: 0, y: 0)

    private static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(-1, value))
    }
}

/// A depth group of the ambient background. A nearer group moves more.
public enum ParallaxDepth: CaseIterable, Equatable, Sendable {
    /// The glow circles.
    case far
    /// The symbols with a blur.
    case middle
    /// The sharp symbols.
    case near
}

/// The size of the parallax motion.
public struct ParallaxConfiguration: Equatable, Sendable {
    /// The offset of the `near` group at a full tilt, in points.
    public var maximumOffset: Double
    /// The part of `maximumOffset` that each group moves, in 0...1.
    public var farFactor: Double
    public var middleFactor: Double
    public var nearFactor: Double

    public init(maximumOffset: Double, farFactor: Double, middleFactor: Double, nearFactor: Double) {
        self.maximumOffset = maximumOffset
        self.farFactor = farFactor
        self.middleFactor = middleFactor
        self.nearFactor = nearFactor
    }

    /// 16 points at most. The glow moves about 6 points and the blurred symbols about 10 points.
    public static let standard = ParallaxConfiguration(
        maximumOffset: 16,
        farFactor: 0.4,
        middleFactor: 0.6,
        nearFactor: 1.0
    )

    public func factor(for depth: ParallaxDepth) -> Double {
        switch depth {
        case .far: farFactor
        case .middle: middleFactor
        case .near: nearFactor
        }
    }

    /// The largest offset of a group on each axis, in points.
    public func maximumOffset(for depth: ParallaxDepth) -> Double {
        maximumOffset * factor(for: depth)
    }
}

public enum ParallaxCalculations {
    /// Makes a tilt from the viewer offset of a `UIMotionEffect`.
    ///
    /// UIKit gives each axis in -1...1. A value outside the range is clamped.
    public static func tilt(viewerHorizontal: Double, viewerVertical: Double) -> ParallaxTilt {
        ParallaxTilt(x: viewerHorizontal, y: viewerVertical)
    }

    /// The offset, in points, of one depth group for a tilt.
    ///
    /// The offset has the same sign as the tilt on each axis. A zero tilt gives a zero offset.
    public static func offset(
        for tilt: ParallaxTilt,
        depth: ParallaxDepth,
        configuration: ParallaxConfiguration = .standard
    ) -> CGSize {
        let distance = configuration.maximumOffset(for: depth)
        return CGSize(width: tilt.x * distance, height: tilt.y * distance)
    }
}
