//
//  ParallaxCalculationsTests.swift
//  GlistenCoreTests
//

import CoreGraphics
import Foundation
import Testing
@testable import GlistenCore

struct ParallaxCalculationsTests {
    private static let tolerance = 1e-9

    // MARK: - ParallaxTilt

    @Test func tiltKeepsValuesInRange() {
        let tilt = ParallaxTilt(x: 0.25, y: -0.75)
        #expect(tilt.x == 0.25)
        #expect(tilt.y == -0.75)
    }

    @Test(arguments: [(2.0, 1.0), (-3.5, -1.0), (1.0, 1.0), (-1.0, -1.0), (1.000_001, 1.0)])
    func tiltClampsEachValue(value: Double, expected: Double) {
        let tilt = ParallaxTilt(x: value, y: -value)
        #expect(tilt.x == expected)
        #expect(tilt.y == -expected)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func tiltMakesANonFiniteValueZero(value: Double) {
        let tilt = ParallaxTilt(x: value, y: value)
        #expect(tilt == .zero)
    }

    @Test func zeroTiltIsZero() {
        #expect(ParallaxTilt.zero.x == 0)
        #expect(ParallaxTilt.zero.y == 0)
    }

    // MARK: - Viewer offset

    @Test func viewerOffsetMapsToTheTilt() {
        let tilt = ParallaxCalculations.tilt(viewerHorizontal: 0.4, viewerVertical: -0.2)
        #expect(tilt == ParallaxTilt(x: 0.4, y: -0.2))
    }

    @Test func viewerOffsetOutsideTheRangeIsClamped() {
        let tilt = ParallaxCalculations.tilt(viewerHorizontal: 1.3, viewerVertical: -7)
        #expect(tilt == ParallaxTilt(x: 1, y: -1))
    }

    // MARK: - Configuration

    @Test func standardMaximumIsSixteenPoints() {
        #expect(ParallaxConfiguration.standard.maximumOffset == 16)
    }

    @Test func standardGroupMaximums() {
        let configuration = ParallaxConfiguration.standard
        #expect(abs(configuration.maximumOffset(for: .far) - 6.4) < Self.tolerance)
        #expect(abs(configuration.maximumOffset(for: .middle) - 9.6) < Self.tolerance)
        #expect(configuration.maximumOffset(for: .near) == 16)
    }

    @Test func nearerGroupsMoveMore() {
        let configuration = ParallaxConfiguration.standard
        #expect(configuration.factor(for: .far) < configuration.factor(for: .middle))
        #expect(configuration.factor(for: .middle) < configuration.factor(for: .near))
    }

    @Test func eachStandardFactorIsAFraction() {
        for depth in ParallaxDepth.allCases {
            #expect((0 ... 1).contains(ParallaxConfiguration.standard.factor(for: depth)))
        }
    }

    // MARK: - Offset

    @Test(arguments: ParallaxDepth.allCases)
    func zeroTiltGivesZeroOffset(depth: ParallaxDepth) {
        #expect(ParallaxCalculations.offset(for: .zero, depth: depth) == .zero)
    }

    @Test func fullTiltMovesTheNearGroupByTheMaximum() {
        let offset = ParallaxCalculations.offset(for: ParallaxTilt(x: 1, y: -1), depth: .near)
        #expect(offset == CGSize(width: 16, height: -16))
    }

    @Test(arguments: ParallaxDepth.allCases)
    func offsetIsTiltTimesTheGroupMaximum(depth: ParallaxDepth) {
        let tilt = ParallaxTilt(x: 0.5, y: -0.25)
        let maximum = ParallaxConfiguration.standard.maximumOffset(for: depth)
        let offset = ParallaxCalculations.offset(for: tilt, depth: depth)
        #expect(abs(Double(offset.width) - 0.5 * maximum) < Self.tolerance)
        #expect(abs(Double(offset.height) + 0.25 * maximum) < Self.tolerance)
    }

    @Test(arguments: ParallaxDepth.allCases)
    func offsetNeverPassesTheGroupMaximum(depth: ParallaxDepth) {
        let maximum = ParallaxConfiguration.standard.maximumOffset(for: depth)
        for step in -10 ... 10 {
            let value = Double(step) / 5
            let offset = ParallaxCalculations.offset(for: ParallaxTilt(x: value, y: -value), depth: depth)
            #expect(abs(Double(offset.width)) <= maximum + Self.tolerance)
            #expect(abs(Double(offset.height)) <= maximum + Self.tolerance)
        }
    }

    @Test func offsetUsesTheGivenConfiguration() {
        let configuration = ParallaxConfiguration(maximumOffset: 8, farFactor: 0.25, middleFactor: 0.5, nearFactor: 1)
        let offset = ParallaxCalculations.offset(for: ParallaxTilt(x: 1, y: 1), depth: .far, configuration: configuration)
        #expect(offset == CGSize(width: 2, height: 2))
    }
}
