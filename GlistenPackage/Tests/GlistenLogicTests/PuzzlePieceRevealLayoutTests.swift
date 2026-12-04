//
//  PuzzlePieceRevealLayoutTests.swift
//  GlistenCoreTests
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation
import Testing
@testable import GlistenLogic

struct PuzzlePieceRevealLayoutTests {
    private static let phoneSize = CGSize(width: 402, height: 874)
    private static let durations: [TimeInterval] = [5, 120]
    private static let seeds: [UInt64] = [0, 1, 42, 0xDEAD_BEEF, .max]

    // MARK: - Determinism

    @Test func sameSizeAndSeedGiveTheSameLayout() {
        let first = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 42)
        let second = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 42)
        #expect(first == second)
    }

    @Test func anotherSeedGivesAnotherLayout() {
        let first = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 42)
        let second = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 43)
        #expect(first.columns == second.columns)
        #expect(first.rows == second.rows)
        #expect(first.placementOrder != second.placementOrder)
        #expect(first.pieces.map(\.right) != second.pieces.map(\.right))
    }

    // MARK: - Grid

    @Test func phoneGridIsFiveByTen() {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 1)
        #expect(layout.columns == 5)
        #expect(layout.rows == 10)
        #expect(layout.pieces.count == 50)
    }

    @Test func invalidAspectRatioGivesASquareGrid() {
        let zero = PuzzlePieceRevealLayout(size: .zero, seed: 1)
        let square = PuzzlePieceRevealLayout(aspectRatio: 1, seed: 1)
        #expect(zero.columns == square.columns && zero.rows == square.rows)
    }

    @Test func piecesCoverTheGridOneTimeEach() {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 3)
        #expect(layout.pieces.map(\.id) == Array(0 ..< layout.pieces.count))
        for piece in layout.pieces {
            #expect(piece.id == piece.row * layout.columns + piece.column)
        }
    }

    // MARK: - Edges

    @Test(arguments: seeds)
    func neighborEdgesInterlock(seed: UInt64) {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
        for piece in layout.pieces {
            if piece.column < layout.columns - 1 {
                let right = layout.pieces[piece.id + 1]
                #expect(piece.right != .flat)
                #expect(piece.right == right.left.opposite)
            }
            if piece.row < layout.rows - 1 {
                let below = layout.pieces[piece.id + layout.columns]
                #expect(piece.bottom != .flat)
                #expect(piece.bottom == below.top.opposite)
            }
        }
    }

    @Test(arguments: seeds)
    func borderEdgesAreFlat(seed: UInt64) {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
        for piece in layout.pieces {
            #expect((piece.row == 0) == (piece.top == .flat))
            #expect((piece.row == layout.rows - 1) == (piece.bottom == .flat))
            #expect((piece.column == 0) == (piece.left == .flat))
            #expect((piece.column == layout.columns - 1) == (piece.right == .flat))
        }
    }

    @Test func edgesUseBothTabsAndBlanks() {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 7)
        let edges = layout.pieces.map(\.right)
        #expect(edges.contains(.tab))
        #expect(edges.contains(.blank))
    }

    // MARK: - Placement order

    @Test func everyPieceIsPlacedExactlyOnce() {
        for seed in UInt64(0) ..< 200 {
            let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
            #expect(layout.placementOrder.sorted() == Array(0 ..< layout.pieces.count))
            for (place, id) in layout.placementOrder.enumerated() {
                #expect(layout.pieces[id].order == place)
            }
        }
    }

    @Test func runsAreConsecutiveInThePlacementOrder() {
        for seed in UInt64(0) ..< 200 {
            let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
            for run in layout.runs {
                let places = run.pieces.map { layout.pieces[$0].order }
                #expect(places == Array(places[0] ..< places[0] + places.count))
            }
        }
    }

    @Test func edgeRunsConnectEachPieceToTheOneBefore() {
        for seed in UInt64(0) ..< 200 {
            let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
            for run in layout.runs where run.kind == .edge {
                for (previous, piece) in zip(run.pieces, run.pieces.dropFirst()) {
                    #expect(Self.areNeighbors(previous, piece, layout: layout))
                }
            }
        }
    }

    @Test func clusterRunsConnectEachPieceToTheCluster() {
        for seed in UInt64(0) ..< 200 {
            let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
            for run in layout.runs where run.kind == .cluster {
                for index in 1 ..< run.pieces.count {
                    let earlier = run.pieces.prefix(index)
                    #expect(earlier.contains { Self.areNeighbors($0, run.pieces[index], layout: layout) })
                }
            }
        }
    }

    @Test func runsHaveSeveralPieces() {
        for seed in UInt64(0) ..< 200 {
            let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
            for run in layout.runs {
                #expect(run.pieces.count >= 2)
                #expect(run.pieces.count <= PuzzlePieceRevealLayout.runLengthRange.upperBound)
            }
        }
    }

    @Test func orderIsMostlyRandomWithSomeRuns() {
        var piecesInRuns = 0
        var totalPieces = 0
        var kinds: Set<PuzzlePieceRevealLayout.RunKind> = []
        for seed in UInt64(0) ..< 200 {
            let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
            // Every brush shows at least one run of 3 or more.
            #expect(layout.runs.contains { $0.pieces.count >= 3 }, "seed \(seed)")
            piecesInRuns += layout.runs.reduce(0) { $0 + $1.pieces.count }
            totalPieces += layout.pieces.count
            kinds.formUnion(layout.runs.map(\.kind))
        }
        let share = Double(piecesInRuns) / Double(totalPieces)
        #expect(share > 0.2)
        #expect(share < 0.6, "most pieces are placed in random order")
        #expect(kinds == [.edge, .cluster])
    }

    // MARK: - Phase and pose

    @Test(arguments: seeds, durations)
    func everyPieceIsBelowTheScreenAtZero(seed: UInt64, duration: TimeInterval) {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
        for piece in layout.pieces {
            let pose = layout.pose(of: piece, progress: 0, duration: duration)
            #expect(layout.phase(of: piece, progress: 0, duration: duration) == 0)
            // The top of the tallest tab is still under the bottom edge.
            #expect(pose.originY - PuzzlePieceRevealLayout.tabDepth > Double(layout.rows))
            #expect(pose.isHome == false)
        }
    }

    @Test(arguments: seeds, durations)
    func everyPieceIsHomeAtOne(seed: UInt64, duration: TimeInterval) {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
        for piece in layout.pieces {
            let pose = layout.pose(of: piece, progress: 1, duration: duration)
            let home = PuzzlePieceRevealLayout.Pose(
                originX: Double(piece.column),
                originY: Double(piece.row),
                rotationDegrees: 0,
                isHome: true
            )
            #expect(pose == home)
        }
    }

    @Test(arguments: durations)
    func lastPieceArrivesAtOne(duration: TimeInterval) {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 9)
        let last = layout.pieces[layout.placementOrder.last!]
        let window = PuzzlePieceRevealLayout.travelWindow(duration: duration)
        #expect(abs(layout.startProgress(of: last, duration: duration) + window - 1) < 1e-12)
        #expect(layout.pose(of: last, progress: 1 - window / 2, duration: duration).isHome == false)
    }

    @Test(arguments: durations)
    func startsFollowThePlacementOrder(duration: TimeInterval) {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 9)
        let starts = layout.placementOrder.map { layout.startProgress(of: layout.pieces[$0], duration: duration) }
        #expect(starts == starts.sorted())
        #expect(starts.first == 0)
    }

    @Test(arguments: durations)
    func phaseIsMonotonicAndPiecesRiseSteadily(duration: TimeInterval) {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 11)
        let steps = 4_000
        for piece in layout.pieces.prefix(16) {
            var previousPhase = 0.0
            var previousY = Double.infinity
            for step in 0 ... steps {
                let progress = Double(step) / Double(steps)
                let phase = layout.phase(of: piece, progress: progress, duration: duration)
                let pose = layout.pose(of: piece, progress: progress, duration: duration)
                #expect(phase >= previousPhase)
                #expect(pose.originY <= previousY, "a piece only moves up")
                previousPhase = phase
                previousY = pose.originY
            }
        }
    }

    @Test func poseEasesOutIntoPlace() {
        let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: 2)
        let piece = layout.pieces[0]
        let start = PuzzlePieceRevealLayout.pose(of: piece, phase: 0, rows: layout.rows)
        let quarter = PuzzlePieceRevealLayout.pose(of: piece, phase: 0.25, rows: layout.rows)
        let home = PuzzlePieceRevealLayout.pose(of: piece, phase: 1, rows: layout.rows)
        // Ease out: more than a quarter of the distance in the first quarter of the time.
        #expect((start.originY - quarter.originY) / (start.originY - home.originY) > 0.25)
        #expect(PuzzlePieceRevealLayout.pose(of: piece, phase: -1, rows: layout.rows) == start)
        #expect(PuzzlePieceRevealLayout.pose(of: piece, phase: 2, rows: layout.rows) == home)
    }

    @Test func travelWindowScalesWithTheDuration() {
        let travel = PuzzlePieceRevealLayout.travelDuration
        #expect(abs(PuzzlePieceRevealLayout.travelWindow(duration: 120) - travel / 120) < 1e-12)
        #expect(abs(PuzzlePieceRevealLayout.travelWindow(duration: 5) - travel / 5) < 1e-12)
        #expect(PuzzlePieceRevealLayout.travelWindow(duration: 0) == 1)
        #expect(PuzzlePieceRevealLayout.travelWindow(duration: .nan) == 1)
        #expect(PuzzlePieceRevealLayout.travelWindow(duration: 0.5) == 1)
    }

    @Test func startPositionsStayInsideTheWidth() {
        for seed in UInt64(0) ..< 50 {
            let layout = PuzzlePieceRevealLayout(size: Self.phoneSize, seed: seed)
            for piece in layout.pieces {
                #expect(piece.startX >= 0 && piece.startX <= Double(layout.columns - 1))
                #expect(abs(piece.startRotationDegrees) <= PuzzlePieceRevealLayout.maximumStartRotation)
            }
        }
    }

    // MARK: - Helpers

    private static func areNeighbors(_ first: Int, _ second: Int, layout: PuzzlePieceRevealLayout) -> Bool {
        let rowDistance = abs(first / layout.columns - second / layout.columns)
        let columnDistance = abs(first % layout.columns - second % layout.columns)
        return rowDistance + columnDistance == 1
    }
}

// MARK: - Small grids

extension PuzzlePieceRevealLayoutTests {
    /// Small grids, down to the 2 x 2 minimum, as (aspect ratio, target piece count).
    private static let smallGrids: [(Double, Int)] = [(1, 4), (1, 6), (1.5, 6), (0.5, 8), (1, 9), (0.3, 10), (3, 10)]

    @Test func minimumGridIsTwoByTwo() {
        let layout = PuzzlePieceRevealLayout(aspectRatio: 1, seed: 0, targetPieceCount: 1)
        #expect(layout.columns == 2)
        #expect(layout.rows == 2)
    }

    @Test(arguments: smallGrids)
    func everySmallGridHasALongRun(aspectRatio: Double, targetPieceCount: Int) {
        for seed in UInt64(0) ..< 500 {
            let layout = PuzzlePieceRevealLayout(
                aspectRatio: aspectRatio,
                seed: seed,
                targetPieceCount: targetPieceCount
            )
            #expect(
                layout.runs.contains { $0.pieces.count >= PuzzlePieceRevealLayout.runLengthRange.lowerBound },
                "\(layout.columns) x \(layout.rows), seed \(seed): \(layout.runs)"
            )
            #expect(layout.placementOrder.sorted() == Array(0 ..< layout.pieces.count))
            for run in layout.runs {
                let places = run.pieces.map { layout.pieces[$0].order }
                #expect(places == Array(places[0] ..< places[0] + places.count))
                for index in 1 ..< run.pieces.count {
                    let earlier = run.pieces.prefix(index)
                    #expect(earlier.contains { Self.areNeighbors($0, run.pieces[index], layout: layout) })
                }
                if run.kind == .edge {
                    for (previous, piece) in zip(run.pieces, run.pieces.dropFirst()) {
                        #expect(Self.areNeighbors(previous, piece, layout: layout))
                    }
                }
            }
        }
    }
}
