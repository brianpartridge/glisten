//
//  AmbientBackgroundLayoutTests.swift
//  GlistenCoreTests
//

import CoreGraphics
import Foundation
import Testing
@testable import GlistenCore

struct AmbientBackgroundLayoutTests {
    private static let width: Double = 402
    private static let height: Double = 874
    private static let phoneSize = CGSize(width: width, height: height)
    /// Times in seconds. A large time is like `timeIntervalSinceReferenceDate`.
    private static let times: [TimeInterval] = [0, 0.5, 7.25, 31, 812_345_678.9]
    private static let tolerance = 1e-6

    private func isClose(_ lhs: Double, _ rhs: Double) -> Bool {
        abs(lhs - rhs) <= Self.tolerance
    }

    private func isClose(_ lhs: CGPoint, _ rhs: CGPoint) -> Bool {
        isClose(Double(lhs.x), Double(rhs.x)) && isClose(Double(lhs.y), Double(rhs.y))
    }

    // MARK: - Counts

    @Test func thereAreThreeOrbsAndSixParticles() {
        #expect(AmbientBackgroundLayout.orbs.count == 3)
        #expect(AmbientBackgroundLayout.particles.count == 6)
        let orbs = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: 3, animated: true)
        let particles = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: 3, animated: true)
        #expect(orbs.count == 3)
        #expect(particles.count == 6)
    }

    @Test func twoParticlesAreBlurred() {
        #expect(AmbientBackgroundLayout.particles.filter(\.isBlurred).count == 2)
    }

    // MARK: - Same result as the view before the move

    /// The orb formulas that `AmbientGlowLayer` used before the move to the package.
    private func oldOrbCenters(in size: CGSize, time: TimeInterval) -> [CGPoint] {
        let width = Double(size.width)
        let height = Double(size.height)
        return [
            CGPoint(x: width * 0.18 + cos(time * 0.20) * 18, y: height * 0.12 + sin(time * 0.18) * 16),
            CGPoint(x: width * 0.84 + sin(time * 0.22 + 1.0) * 16, y: height * 0.36 + cos(time * 0.19 + 0.8) * 18),
            CGPoint(x: width * 0.42 + sin(time * 0.17 + 2.2) * 14, y: height * 0.88 + cos(time * 0.16 + 1.4) * 12)
        ]
    }

    @Test(arguments: times)
    func orbCentersMatchTheOldFormulas(time: TimeInterval) throws {
        let placements = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: true)
        let old = oldOrbCenters(in: Self.phoneSize, time: time)
        try #require(placements.count == old.count)
        for (placement, center) in zip(placements, old) {
            // A large time loses some precision in the sum of the phase, so allow more.
            #expect(abs(Double(placement.center.x - center.x)) < 1e-4)
            #expect(abs(Double(placement.center.y - center.y)) < 1e-4)
        }
    }

    @Test func orbDiametersAreFractionsOfTheWidth() {
        let placements = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: 0, animated: true)
        let width: Double = 402
        let expected: [Double] = [width * 0.80, width * 0.58, width * 0.52]
        #expect(placements.map(\.diameter) == expected)
    }

    @Test(arguments: times)
    func particlesMatchTheOldFormulas(time: TimeInterval) throws {
        let placements = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: time, animated: true)
        let particles = AmbientBackgroundLayout.particles
        try #require(placements.count == particles.count)
        let width = Double(Self.phoneSize.width)
        let height = Double(Self.phoneSize.height)
        for (placement, particle) in zip(placements, particles) {
            let x = particle.baseX * width + sin(time * particle.speed + particle.phase) * particle.driftX * width
            let y = particle.baseY * height
                + cos(time * (particle.speed * 0.88) + particle.phase) * particle.driftY * height
            let rotation = sin(time * particle.speed + particle.phase) * particle.rotationRange
            #expect(abs(Double(placement.center.x) - x) < 1e-4)
            #expect(abs(Double(placement.center.y) - y) < 1e-4)
            #expect(abs(placement.rotation - rotation) < 1e-4)
        }
    }

    // MARK: - Time 0

    @Test func orbsAtTimeZero() throws {
        let placements = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: 0, animated: true)
        try #require(placements.count == 3)
        let width: Double = 402
        let height: Double = 874
        // cos(0) * 18 = 18 and sin(0) * 16 = 0.
        let first = CGPoint(x: width * 0.18 + 18, y: height * 0.12)
        let second = CGPoint(x: width * 0.84 + sin(1.0) * 16, y: height * 0.36 + cos(0.8) * 18)
        let third = CGPoint(x: width * 0.42 + sin(2.2) * 14, y: height * 0.88 + cos(1.4) * 12)
        #expect(isClose(placements[0].center, first))
        #expect(isClose(placements[1].center, second))
        #expect(isClose(placements[2].center, third))
    }

    @Test func firstParticleAtTimeZero() throws {
        let placements = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: 0, animated: true)
        let first = try #require(placements.first)
        let width: Double = 402
        let height: Double = 874
        let expected = CGPoint(x: width * 0.12 + sin(0.4) * 0.018 * width, y: height * 0.14 + cos(0.4) * 0.018 * height)
        #expect(isClose(first.center, expected))
        #expect(isClose(first.rotation, sin(0.4) * 10))
    }

    // MARK: - Drift limits

    @Test func orbsStayWithinTheirDrift() {
        for step in 0 ..< 400 {
            let time = Double(step) * 0.37
            let placements = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: true)
            for (placement, orb) in zip(placements, AmbientBackgroundLayout.orbs) {
                let dx = abs(Double(placement.center.x) - orb.baseX * Self.width)
                let dy = abs(Double(placement.center.y) - orb.baseY * Self.height)
                #expect(dx <= orb.driftX.amplitude + Self.tolerance)
                #expect(dy <= orb.driftY.amplitude + Self.tolerance)
            }
        }
    }

    @Test func particlesStayWithinTheirDriftAndRotation() {
        for step in 0 ..< 400 {
            let time = Double(step) * 0.37
            let placements = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: time, animated: true)
            for (placement, particle) in zip(placements, AmbientBackgroundLayout.particles) {
                let dx = abs(Double(placement.center.x) - particle.baseX * Self.width)
                let dy = abs(Double(placement.center.y) - particle.baseY * Self.height)
                #expect(dx <= particle.driftX * Self.width + Self.tolerance)
                #expect(dy <= particle.driftY * Self.height + Self.tolerance)
                #expect(abs(placement.rotation) <= particle.rotationRange + Self.tolerance)
            }
        }
    }

    @Test func eachElementStaysOnTheScreen() {
        for step in 0 ..< 200 {
            let time = Double(step) * 0.53
            let orbs = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: true)
            let particles = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: time, animated: true)
            for center in orbs.map(\.center) + particles.map(\.center) {
                #expect((0 ... Self.width).contains(Double(center.x)))
                #expect((0 ... Self.height).contains(Double(center.y)))
            }
        }
    }

    // MARK: - Reduce Motion

    @Test(arguments: times)
    func withNoAnimationEachElementIsAtItsBase(time: TimeInterval) {
        let orbs = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: false)
        for (placement, orb) in zip(orbs, AmbientBackgroundLayout.orbs) {
            #expect(placement.center == CGPoint(x: orb.baseX * Self.width, y: orb.baseY * Self.height))
        }
        let particles = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: time, animated: false)
        for (placement, particle) in zip(particles, AmbientBackgroundLayout.particles) {
            #expect(placement.center == CGPoint(x: particle.baseX * Self.width, y: particle.baseY * Self.height))
            #expect(placement.rotation == 0)
        }
    }

    @Test func aZeroSizeGivesFinitePlacements() {
        let orbs = AmbientBackgroundLayout.orbPlacements(in: .zero, time: 4, animated: true)
        let particles = AmbientBackgroundLayout.particlePlacements(in: .zero, time: 4, animated: true)
        #expect(orbs.allSatisfy { $0.center.x.isFinite && $0.center.y.isFinite && $0.diameter == 0 })
        #expect(particles.allSatisfy { $0.center.x.isFinite && $0.center.y.isFinite })
    }

    // MARK: - Parallax

    @Test func depthGroups() {
        #expect(AmbientBackgroundLayout.Orb.depth == .far)
        let depths = AmbientBackgroundLayout.particles.map(\.depth)
        #expect(depths == [.near, .near, .middle, .middle, .near, .near])
    }

    @Test(arguments: times)
    func zeroTiltChangesNothing(time: TimeInterval) {
        let size = Self.phoneSize
        #expect(
            AmbientBackgroundLayout.orbPlacements(in: size, time: time, animated: true, tilt: .zero)
                == AmbientBackgroundLayout.orbPlacements(in: size, time: time, animated: true)
        )
        #expect(
            AmbientBackgroundLayout.particlePlacements(in: size, time: time, animated: true, tilt: .zero)
                == AmbientBackgroundLayout.particlePlacements(in: size, time: time, animated: true)
        )
    }

    @Test(arguments: times)
    func tiltMovesOrbsByTheFarOffset(time: TimeInterval) throws {
        let tilt = ParallaxTilt(x: 0.5, y: -1)
        let still = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: true)
        let tilted = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: true, tilt: tilt)
        let offset = ParallaxCalculations.offset(for: tilt, depth: .far)
        try #require(still.count == tilted.count)
        for (before, after) in zip(still, tilted) {
            #expect(isClose(Double(after.center.x - before.center.x), Double(offset.width)))
            #expect(isClose(Double(after.center.y - before.center.y), Double(offset.height)))
            #expect(after.diameter == before.diameter)
        }
    }

    @Test(arguments: times)
    func tiltMovesEachParticleByTheOffsetOfItsGroup(time: TimeInterval) throws {
        let tilt = ParallaxTilt(x: -1, y: 0.75)
        let still = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: time, animated: true)
        let tilted = AmbientBackgroundLayout.particlePlacements(
            in: Self.phoneSize, time: time, animated: true, tilt: tilt
        )
        try #require(still.count == AmbientBackgroundLayout.particles.count)
        try #require(tilted.count == AmbientBackgroundLayout.particles.count)
        for index in still.indices {
            let depth = AmbientBackgroundLayout.particles[index].depth
            let offset = ParallaxCalculations.offset(for: tilt, depth: depth)
            #expect(isClose(Double(tilted[index].center.x - still[index].center.x), Double(offset.width)))
            #expect(isClose(Double(tilted[index].center.y - still[index].center.y), Double(offset.height)))
            #expect(tilted[index].rotation == still[index].rotation)
        }
    }

    @Test func sharpSymbolsMoveMoreThanBlurredSymbolsAndGlow() throws {
        let tilt = ParallaxTilt(x: 1, y: 0)
        let still = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: 0, animated: true)
        let tilted = AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: 0, animated: true, tilt: tilt)
        let orbStill = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: 0, animated: true)
        let orbTilted = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: 0, animated: true, tilt: tilt)
        try #require(still.count >= 3)
        try #require(tilted.count >= 3)
        let sharp = Double(tilted[0].center.x - still[0].center.x)
        let blurred = Double(tilted[2].center.x - still[2].center.x)
        let glow = Double(try #require(orbTilted.first).center.x - (try #require(orbStill.first)).center.x)
        #expect(isClose(sharp, 16))
        #expect(glow < blurred)
        #expect(blurred < sharp)
    }

    @Test func fullTiltKeepsEachElementOnTheScreen() {
        let tilts = [ParallaxTilt(x: 1, y: 1), ParallaxTilt(x: -1, y: -1), ParallaxTilt(x: 1, y: -1), ParallaxTilt(x: -1, y: 1)]
        for tilt in tilts {
            for step in 0 ..< 100 {
                let time = Double(step) * 0.71
                let orbs = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: true, tilt: tilt)
                let particles = AmbientBackgroundLayout.particlePlacements(
                    in: Self.phoneSize, time: time, animated: true, tilt: tilt
                )
                for center in orbs.map(\.center) + particles.map(\.center) {
                    #expect((0 ... Self.width).contains(Double(center.x)))
                    #expect((0 ... Self.height).contains(Double(center.y)))
                }
            }
        }
    }

    @Test(arguments: times)
    func withNoAnimationTheTiltHasNoEffect(time: TimeInterval) {
        let tilt = ParallaxTilt(x: 1, y: -1)
        #expect(
            AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: false, tilt: tilt)
                == AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: time, animated: false)
        )
        #expect(
            AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: time, animated: false, tilt: tilt)
                == AmbientBackgroundLayout.particlePlacements(in: Self.phoneSize, time: time, animated: false)
        )
    }

    @Test func tiltUsesTheGivenConfiguration() throws {
        let configuration = ParallaxConfiguration(maximumOffset: 8, farFactor: 0.5, middleFactor: 0.75, nearFactor: 1)
        let tilt = ParallaxTilt(x: 1, y: 1)
        let still = AmbientBackgroundLayout.orbPlacements(in: Self.phoneSize, time: 2, animated: true)
        let tilted = AmbientBackgroundLayout.orbPlacements(
            in: Self.phoneSize, time: 2, animated: true, tilt: tilt, configuration: configuration
        )
        let before = try #require(still.first)
        let after = try #require(tilted.first)
        #expect(isClose(Double(after.center.x - before.center.x), 4))
        #expect(isClose(Double(after.center.y - before.center.y), 4))
    }
}
