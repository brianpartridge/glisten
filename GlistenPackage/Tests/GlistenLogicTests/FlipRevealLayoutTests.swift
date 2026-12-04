//
//  FlipRevealLayoutTests.swift
//  GlistenCoreTests
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation
import Testing
@testable import GlistenLogic

struct FlipRevealLayoutTests {
    private static let phoneSize = CGSize(width: 402, height: 874)
    private static let durations: [TimeInterval] = [5, 120]
    private static let seeds: [UInt64] = [0, 1, 42, 0xDEAD_BEEF, .max]

    // MARK: - Determinism

    @Test func sameSizeAndSeedGiveTheSameLayout() {
        #expect(FlipRevealLayout(size: Self.phoneSize, seed: 42) == FlipRevealLayout(size: Self.phoneSize, seed: 42))
    }

    @Test func anotherSeedGivesAnotherOrder() {
        let first = FlipRevealLayout(size: Self.phoneSize, seed: 42)
        let second = FlipRevealLayout(size: Self.phoneSize, seed: 43)
        #expect(first.columns == second.columns)
        #expect(first.rows == second.rows)
        #expect(first.revealOrder != second.revealOrder)
    }

    // MARK: - Grid

    @Test func phoneGridIsNearTheTargetCount() {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: 1)
        #expect(layout.columns == 8)
        #expect(layout.rows == 16)
        #expect(layout.tileCount == 128)
    }

    @Test func gridMatchesGridCalculations() {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: 1)
        let expected = GridCalculations.gridDimensions(
            totalTiles: FlipRevealLayout.targetTileCount,
            aspectRatio: Double(Self.phoneSize.width / Self.phoneSize.height)
        )
        #expect(layout.columns == expected.columns)
        #expect(layout.rows == expected.rows)
    }

    @Test func fixedTileCountGivesTheSameGridForEveryDuration() {
        // The layout has no duration input. Only the timing of each flip depends on the duration.
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: 7)
        for duration in Self.durations {
            for tile in layout.tiles {
                #expect(layout.phase(of: tile, progress: 0, duration: duration) == 0)
                #expect(layout.phase(of: tile, progress: 1, duration: duration) == 1)
            }
        }
        // The old adapter used `Int(duration)` tiles: 5 in the simulator. The new grid does not.
        #expect(layout.tileCount > 100)
    }

    @Test func tilesCoverTheGridOneTimeEach() {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: 3)
        #expect(layout.tiles.map(\.id) == Array(0 ..< layout.tileCount))
        let cells = Set(layout.tiles.map { "\($0.row),\($0.column)" })
        #expect(cells.count == layout.columns * layout.rows)
        for tile in layout.tiles {
            #expect(tile.id == tile.row * layout.columns + tile.column)
        }
    }

    @Test(arguments: seeds)
    func revealOrderIsAPermutationOfAllTiles(seed: UInt64) {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: seed)
        #expect(layout.revealOrder.sorted() == Array(0 ..< layout.tileCount))
        for (place, id) in layout.revealOrder.enumerated() {
            #expect(layout.tiles[id].order == place)
        }
    }

    @Test func invalidAspectRatioGivesASquareGrid() {
        let zero = FlipRevealLayout(size: .zero, seed: 1)
        let infinite = FlipRevealLayout(aspectRatio: .infinity, seed: 1)
        let square = FlipRevealLayout(aspectRatio: 1, seed: 1)
        #expect(zero.columns == square.columns && zero.rows == square.rows)
        #expect(infinite.columns == square.columns && infinite.rows == square.rows)
    }

    // MARK: - Phase

    @Test(arguments: seeds, durations)
    func everyTileIsHiddenAtZero(seed: UInt64, duration: TimeInterval) {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: seed)
        for tile in layout.tiles {
            let phase = layout.phase(of: tile, progress: 0, duration: duration)
            #expect(phase == 0)
            #expect(FlipRevealLayout.pose(phase: phase) == FlipRevealLayout.Pose(rotationDegrees: 0, showsImage: false))
        }
    }

    @Test(arguments: seeds, durations)
    func everyTileIsCompleteAtOne(seed: UInt64, duration: TimeInterval) {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: seed)
        for tile in layout.tiles {
            let phase = layout.phase(of: tile, progress: 1, duration: duration)
            #expect(phase == 1)
            let complete = FlipRevealLayout.Pose(rotationDegrees: 180, showsImage: true)
            #expect(FlipRevealLayout.pose(phase: phase) == complete)
        }
    }

    @Test(arguments: durations)
    func lastTileEndsAtOne(duration: TimeInterval) {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: 9)
        let last = layout.tiles[layout.revealOrder.last!]
        let start = layout.startProgress(of: last, duration: duration)
        let window = FlipRevealLayout.flipWindow(duration: duration)
        #expect(abs(start + window - 1) < 1e-12)
        #expect(layout.phase(of: last, progress: 1 - window / 2, duration: duration) > 0.4)
    }

    @Test(arguments: durations)
    func startsFollowTheRevealOrder(duration: TimeInterval) {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: 9)
        let starts = layout.revealOrder.map { layout.startProgress(of: layout.tiles[$0], duration: duration) }
        #expect(starts == starts.sorted())
        #expect(starts.first! > 0)
    }

    @Test(arguments: durations)
    func phaseIsMonotonicInProgress(duration: TimeInterval) {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: 11)
        let steps = 4_000
        for tile in layout.tiles.prefix(32) {
            var previousPhase = 0.0
            var previousRotation = 0.0
            for step in 0 ... steps {
                let progress = Double(step) / Double(steps)
                let phase = layout.phase(of: tile, progress: progress, duration: duration)
                let rotation = FlipRevealLayout.pose(phase: phase).rotationDegrees
                #expect(phase >= previousPhase)
                #expect(rotation >= previousRotation)
                previousPhase = phase
                previousRotation = rotation
            }
        }
    }

    @Test func flipWindowScalesWithTheDuration() {
        #expect(abs(FlipRevealLayout.flipWindow(duration: 120) - 0.8 / 120) < 1e-12)
        #expect(abs(FlipRevealLayout.flipWindow(duration: 5) - 0.16) < 1e-12)
        let ratio = FlipRevealLayout.flipWindow(duration: 5) / FlipRevealLayout.flipWindow(duration: 120)
        #expect(abs(ratio - 24) < 1e-9)
    }

    @Test func flipWindowIsOneForAnInvalidOrShortDuration() {
        #expect(FlipRevealLayout.flipWindow(duration: 0) == 1)
        #expect(FlipRevealLayout.flipWindow(duration: -5) == 1)
        #expect(FlipRevealLayout.flipWindow(duration: .nan) == 1)
        #expect(FlipRevealLayout.flipWindow(duration: 0.5) == 1)
    }

    @Test(arguments: durations)
    func oneFlipTakesOneWindowOfProgress(duration: TimeInterval) {
        let layout = FlipRevealLayout(size: Self.phoneSize, seed: 13)
        let tile = layout.tiles[layout.revealOrder[layout.tileCount / 2]]
        let start = layout.startProgress(of: tile, duration: duration)
        let window = FlipRevealLayout.flipWindow(duration: duration)
        #expect(layout.phase(of: tile, progress: start, duration: duration) == 0)
        #expect(abs(layout.phase(of: tile, progress: start + window / 2, duration: duration) - 0.5) < 1e-9)
        #expect(layout.phase(of: tile, progress: start + window, duration: duration) > 1 - 1e-9)
        #expect(layout.phase(of: tile, progress: start + window * 1.01, duration: duration) == 1)
    }

    // MARK: - Pose

    @Test func poseSwapsToTheImageAtNinetyDegrees() {
        #expect(FlipRevealLayout.pose(phase: 0.499).showsImage == false)
        #expect(FlipRevealLayout.pose(phase: 0.5) == FlipRevealLayout.Pose(rotationDegrees: 90, showsImage: true))
        #expect(FlipRevealLayout.pose(phase: 0.499).rotationDegrees < 90)
    }

    @Test func eachHalfUsesAnEaseInOutCurve() {
        // A quarter of the way through each half, ease-in-out is less than a quarter done.
        // Halfway through each half, it is exactly half done.
        #expect(FlipRevealLayout.pose(phase: 0.125).rotationDegrees < 22.5)
        #expect(abs(FlipRevealLayout.pose(phase: 0.25).rotationDegrees - 45) < 1e-9)
        #expect(FlipRevealLayout.pose(phase: 0.375).rotationDegrees > 67.5)
        #expect(FlipRevealLayout.pose(phase: 0.625).rotationDegrees < 112.5)
        #expect(abs(FlipRevealLayout.pose(phase: 0.75).rotationDegrees - 135) < 1e-9)
    }

    @Test func poseClampsThePhase() {
        #expect(FlipRevealLayout.pose(phase: -1) == FlipRevealLayout.pose(phase: 0))
        #expect(FlipRevealLayout.pose(phase: 2) == FlipRevealLayout.pose(phase: 1))
    }
}
