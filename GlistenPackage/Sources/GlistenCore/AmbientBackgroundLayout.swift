//
//  AmbientBackgroundLayout.swift
//  GlistenCore
//

import CoreGraphics
import Foundation

/// The positions of the glow circles and the symbols of the ambient background.
///
/// The layout is pure. It never reads a clock. The view gives it the size and a time in
/// seconds from one `TimelineView`. With `animated` false (Reduce Motion), each element
/// stays at its base position and does not rotate.
///
/// A parallax tilt moves each element by the offset of its depth group
/// (`ParallaxCalculations.offset`). The glow circles are `far`, the blurred symbols are
/// `middle`, and the sharp symbols are `near`. With `animated` false, the tilt has no effect.
public enum AmbientBackgroundLayout {
    /// One motion on one axis: `sin(time * speed + phase) * amplitude`.
    public struct Wave: Equatable, Sendable {
        public let amplitude: Double
        public let speed: Double
        public let phase: Double

        public init(amplitude: Double, speed: Double, phase: Double) {
            self.amplitude = amplitude
            self.speed = speed
            self.phase = phase
        }

        public func value(at time: TimeInterval) -> Double {
            sin(time * speed + phase) * amplitude
        }
    }

    /// One blurred glow circle. The drift amplitudes are in points.
    public struct Orb: Equatable, Sendable {
        /// All glow circles move as one group.
        public static let depth = ParallaxDepth.far

        /// The base center, as a fraction of the width and the height.
        public let baseX: Double
        public let baseY: Double
        /// The diameter, as a fraction of the width.
        public let diameterFraction: Double
        public let driftX: Wave
        public let driftY: Wave
    }

    /// One floating symbol. The drift amplitudes are fractions of the width and the height.
    public struct Particle: Equatable, Sendable {
        public let baseX: Double
        public let baseY: Double
        public let driftX: Double
        public let driftY: Double
        /// The font size, in points.
        public let size: Double
        public let opacity: Double
        /// The blur radius, in points. A blurred symbol looks farther away.
        public let blur: Double
        public let speed: Double
        public let phase: Double
        /// The largest rotation, in degrees, on each side of zero.
        public let rotationRange: Double

        public var isBlurred: Bool { blur > 0 }

        /// A blurred symbol looks farther away, so it moves less.
        public var depth: ParallaxDepth { isBlurred ? .middle : .near }
    }

    /// The place of one glow circle at one time.
    public struct OrbPlacement: Equatable, Sendable {
        public let center: CGPoint
        public let diameter: Double
    }

    /// The place of one symbol at one time.
    public struct ParticlePlacement: Equatable, Sendable {
        public let center: CGPoint
        /// The rotation, in degrees.
        public let rotation: Double
    }

    /// The three glow circles, from back to front.
    public static let orbs: [Orb] = [
        Orb(
            baseX: 0.18, baseY: 0.12, diameterFraction: 0.80,
            driftX: Wave(amplitude: 18, speed: 0.20, phase: .pi / 2),
            driftY: Wave(amplitude: 16, speed: 0.18, phase: 0)
        ),
        Orb(
            baseX: 0.84, baseY: 0.36, diameterFraction: 0.58,
            driftX: Wave(amplitude: 16, speed: 0.22, phase: 1.0),
            driftY: Wave(amplitude: 18, speed: 0.19, phase: 0.8 + .pi / 2)
        ),
        Orb(
            baseX: 0.42, baseY: 0.88, diameterFraction: 0.52,
            driftX: Wave(amplitude: 14, speed: 0.17, phase: 2.2),
            driftY: Wave(amplitude: 12, speed: 0.16, phase: 1.4 + .pi / 2)
        )
    ]

    /// The vertical drift of a symbol is a little slower than its horizontal drift.
    public static let particleVerticalSpeedRatio = 0.88

    /// The six symbols. The view gives symbol `index % names.count` to particle `index`.
    public static let particles: [Particle] = [
        // A table of values reads best with one row on each line.
        // swiftlint:disable line_length
        Particle(baseX: 0.12, baseY: 0.14, driftX: 0.018, driftY: 0.018, size: 14, opacity: 0.10, blur: 0, speed: 0.44, phase: 0.4, rotationRange: 10),
        Particle(baseX: 0.88, baseY: 0.18, driftX: 0.016, driftY: 0.020, size: 16, opacity: 0.09, blur: 0, speed: 0.38, phase: 1.8, rotationRange: 12),
        Particle(baseX: 0.20, baseY: 0.42, driftX: 0.014, driftY: 0.016, size: 12, opacity: 0.08, blur: 0.8, speed: 0.46, phase: 2.6, rotationRange: 14),
        Particle(baseX: 0.84, baseY: 0.54, driftX: 0.015, driftY: 0.017, size: 18, opacity: 0.07, blur: 1.2, speed: 0.40, phase: 3.4, rotationRange: 8),
        Particle(baseX: 0.18, baseY: 0.78, driftX: 0.017, driftY: 0.014, size: 13, opacity: 0.09, blur: 0, speed: 0.42, phase: 4.2, rotationRange: 12),
        Particle(baseX: 0.70, baseY: 0.86, driftX: 0.014, driftY: 0.012, size: 11, opacity: 0.08, blur: 0, speed: 0.48, phase: 5.0, rotationRange: 10)
        // swiftlint:enable line_length
    ]

    /// The place of each glow circle, in the order of `orbs`.
    public static func orbPlacements(
        in size: CGSize,
        time: TimeInterval,
        animated: Bool,
        tilt: ParallaxTilt = .zero,
        configuration: ParallaxConfiguration = .standard
    ) -> [OrbPlacement] {
        let width = Double(size.width)
        let height = Double(size.height)
        let shift = parallaxShift(for: Orb.depth, tilt: tilt, configuration: configuration, animated: animated)
        return orbs.map { orb in
            let driftX = animated ? orb.driftX.value(at: time) : 0
            let driftY = animated ? orb.driftY.value(at: time) : 0
            return OrbPlacement(
                center: CGPoint(
                    x: orb.baseX * width + driftX + shift.width,
                    y: orb.baseY * height + driftY + shift.height
                ),
                diameter: orb.diameterFraction * width
            )
        }
    }

    /// The place of each symbol, in the order of `particles`.
    public static func particlePlacements(
        in size: CGSize,
        time: TimeInterval,
        animated: Bool,
        tilt: ParallaxTilt = .zero,
        configuration: ParallaxConfiguration = .standard
    ) -> [ParticlePlacement] {
        let width = Double(size.width)
        let height = Double(size.height)
        return particles.map { particle in
            guard animated else {
                return ParticlePlacement(
                    center: CGPoint(x: particle.baseX * width, y: particle.baseY * height),
                    rotation: 0
                )
            }
            let angle = time * particle.speed + particle.phase
            let verticalAngle = time * particle.speed * particleVerticalSpeedRatio + particle.phase
            let shift = parallaxShift(for: particle.depth, tilt: tilt, configuration: configuration, animated: true)
            return ParticlePlacement(
                center: CGPoint(
                    x: particle.baseX * width + sin(angle) * particle.driftX * width + shift.width,
                    y: particle.baseY * height + cos(verticalAngle) * particle.driftY * height + shift.height
                ),
                rotation: sin(angle) * particle.rotationRange
            )
        }
    }

    /// The parallax offset of a group. With Reduce Motion, nothing moves.
    private static func parallaxShift(
        for depth: ParallaxDepth,
        tilt: ParallaxTilt,
        configuration: ParallaxConfiguration,
        animated: Bool
    ) -> (width: Double, height: Double) {
        guard animated else { return (0, 0) }
        let offset = ParallaxCalculations.offset(for: tilt, depth: depth, configuration: configuration)
        return (Double(offset.width), Double(offset.height))
    }
}
