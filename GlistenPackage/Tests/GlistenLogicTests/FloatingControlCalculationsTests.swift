//
//  FloatingControlCalculationsTests.swift
//  GlistenTests
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation
import Testing
@testable import GlistenLogic

struct FloatingControlCalculationsTests {
    private let bounds = CGRect(x: 0, y: 100, width: 400, height: 700)

    @Test(arguments: [
        (FloatingControlCorner.topLeading, CGPoint(x: 60, y: 160)),
        (.topTrailing, CGPoint(x: 340, y: 160)),
        (.bottomLeading, CGPoint(x: 60, y: 740)),
        (.bottomTrailing, CGPoint(x: 340, y: 740))
    ])
    func centerOfEachCorner(corner: FloatingControlCorner, expected: CGPoint) {
        let center = FloatingControlCalculations.center(of: corner, in: bounds, diameter: 40, margin: 40)
        #expect(center == expected)
    }

    @Test func defaultCenterKeepsTheMarginFromTheEdges() {
        let center = FloatingControlCalculations.center(of: .bottomTrailing, in: bounds)
        let radius = FloatingControlCalculations.restingDiameter / 2
        #expect(bounds.maxX - (center.x + radius) == FloatingControlCalculations.margin)
        #expect(bounds.maxY - (center.y + radius) == FloatingControlCalculations.margin)
    }

    @Test func smallBoundsCenterTheControl() {
        let small = CGRect(x: 0, y: 0, width: 50, height: 300)
        let center = FloatingControlCalculations.center(of: .topTrailing, in: small, diameter: 40, margin: 20)
        #expect(center == CGPoint(x: 25, y: 40))
    }

    @Test(arguments: [
        (CGPoint(x: 10, y: 110), FloatingControlCorner.topLeading),
        (CGPoint(x: 390, y: 110), .topTrailing),
        (CGPoint(x: 10, y: 790), .bottomLeading),
        (CGPoint(x: 390, y: 790), .bottomTrailing),
        (CGPoint(x: 199, y: 449), .topLeading),
        (CGPoint(x: 201, y: 451), .bottomTrailing)
    ])
    func nearestCornerInsideTheBounds(point: CGPoint, expected: FloatingControlCorner) {
        #expect(FloatingControlCalculations.nearestCorner(to: point, in: bounds) == expected)
    }

    @Test func aFlickPastTheEdgeSelectsTheCornerOnThatSide() {
        // The drag ends near the bottom trailing corner, but the predicted end is far up and left.
        let predictedEnd = CGPoint(x: -300, y: -500)
        #expect(FloatingControlCalculations.nearestCorner(to: predictedEnd, in: bounds) == .topLeading)
    }

    @Test func nearestCornerOfACornerCenterIsThatCorner() {
        for corner in FloatingControlCorner.allCases {
            let center = FloatingControlCalculations.center(of: corner, in: bounds)
            #expect(FloatingControlCalculations.nearestCorner(to: center, in: bounds) == corner)
        }
    }

    @Test func countdownDiameterIsHalfTheWidth() {
        #expect(FloatingControlCalculations.countdownDiameter(in: bounds) == 200)
    }

    @Test(arguments: [
        (-0.5, 0),
        (0.0, 0),
        (0.426, 42),
        (0.999, 99),
        (1.0, 100),
        (1.5, 100)
    ])
    func progressPercent(progress: Double, expected: Int) {
        #expect(FloatingControlCalculations.progressPercent(progress) == expected)
    }
}

struct FloatingControlTickTests {
    @Test func ticksAreAtTheStartAndTheMilestoneSounds() {
        #expect(FloatingControlCalculations.tickFractions == [0, 0.25, 0.5, 0.75])
    }

    @Test func theStartTickIsReachedWhenTheRingStartsToFill() {
        #expect(FloatingControlCalculations.isTickReached(0, progress: 0) == false)
        #expect(FloatingControlCalculations.isTickReached(0, progress: 0.001))
    }

    @Test func aTickIsReachedWhenTheMilestoneSoundPlays() {
        // The milestone sound plays when the progress is equal to or more than the milestone.
        let fifty = BrushingCalculations.newMilestones(elapsed: 60, brushingDuration: 120, alreadyReached: [25])
        #expect(fifty == [50])
        #expect(FloatingControlCalculations.isTickReached(0.5, progress: 0.5))
        #expect(FloatingControlCalculations.isTickReached(0.5, progress: 0.499) == false)
    }

    @Test(arguments: [
        (40.0 as CGFloat, 4.0 as CGFloat),
        (72, 6),
        (150, 12),
        (200, 16)
    ])
    func ringLineWidthScalesWithTheDiameter(diameter: CGFloat, expected: CGFloat) {
        #expect(FloatingControlCalculations.ringLineWidth(diameter: diameter) == expected)
    }
}

struct FloatingControlLayoutTests {
    @Test(arguments: [
        (BrushingState.none, true),
        (.countdown(remaining: 3), true),
        (.countdown(remaining: 1), true),
        (.brushing(elapsed: 0), false),
        (.completed, false)
    ])
    func theControlStartsInTheCenter(state: BrushingState, expected: Bool) {
        #expect(FloatingControlCalculations.isCenterLayout(state) == expected)
    }
}
