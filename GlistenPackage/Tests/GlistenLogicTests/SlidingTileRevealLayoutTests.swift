//
//  SlidingTileRevealLayoutTests.swift
//  GlistenCoreTests
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation
import Testing
@testable import GlistenLogic

struct SlidingTileRevealLayoutTests {
    private static let phoneSize = CGSize(width: 402, height: 874)
    private static let durations: [TimeInterval] = [5, 120]
    private static let seeds: [UInt64] = [0, 1, 42, 0xDEAD_BEEF, .max]

    // MARK: - Determinism

    @Test func sameSizeAndSeedGiveTheSameLayout() {
        let first = SlidingTileRevealLayout(size: Self.phoneSize, seed: 42)
        let second = SlidingTileRevealLayout(size: Self.phoneSize, seed: 42)
        #expect(first == second)
    }

    @Test func anotherSeedGivesAnotherPuzzle() {
        let first = SlidingTileRevealLayout(size: Self.phoneSize, seed: 42)
        let second = SlidingTileRevealLayout(size: Self.phoneSize, seed: 43)
        #expect(first.columns == second.columns)
        #expect(first.rows == second.rows)
        #expect(first.start != second.start)
    }

    // MARK: - Grid

    @Test func phoneGridIsThreeBySix() {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: 1)
        #expect(layout.columns == 3)
        #expect(layout.rows == 6)
        #expect(layout.cellCount == 18)
        #expect(layout.blankTile == 17)
    }

    @Test func gridHasAtLeastThreeColumnsAndRows() {
        for aspectRatio in [0.05, 0.2, 1, 5, 20] {
            let grid = SlidingTileRevealLayout.gridDimensions(aspectRatio: aspectRatio)
            #expect(grid.columns >= 3)
            #expect(grid.rows >= 3)
        }
    }

    @Test func invalidAspectRatioGivesASquareGrid() {
        let zero = SlidingTileRevealLayout.gridDimensions(aspectRatio: 0)
        let infinite = SlidingTileRevealLayout.gridDimensions(aspectRatio: .infinity)
        let square = SlidingTileRevealLayout.gridDimensions(aspectRatio: 1)
        #expect(zero == square)
        #expect(infinite == square)
    }

    // MARK: - Start state

    @Test func startIsAPermutationOfAllTiles() {
        for seed in UInt64(0) ..< 200 {
            let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
            #expect(layout.start.sorted() == Array(0 ..< layout.cellCount))
        }
    }

    @Test func noTileStartsAtHome() {
        for seed in UInt64(0) ..< 1_000 {
            let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
            for (cell, tile) in layout.start.enumerated() where tile != layout.blankTile {
                #expect(tile != cell, "seed \(seed): tile \(tile) starts at home")
            }
        }
    }

    @Test func noTileStartsNextToAHomeNeighborInItsFinalPlace() {
        for seed in UInt64(0) ..< 1_000 {
            let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
            #expect(Self.correctNeighborPairs(layout.start, layout: layout) == 0, "seed \(seed)")
        }
    }

    private static let otherSizes = [
        CGSize(width: 400, height: 400),
        CGSize(width: 874, height: 402),
        CGSize(width: 300, height: 1200)
    ]

    @Test(arguments: otherSizes)
    func startRulesHoldForOtherShapes(size: CGSize) {
        for seed in UInt64(0) ..< 200 {
            let layout = SlidingTileRevealLayout(size: size, seed: seed)
            for (cell, tile) in layout.start.enumerated() where tile != layout.blankTile {
                #expect(tile != cell)
            }
            #expect(Self.correctNeighborPairs(layout.start, layout: layout) == 0)
            #expect(Self.replay(layout) == Array(0 ..< layout.cellCount))
        }
    }

    @Test func startRulesCheckFindsViolations() {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: 1)
        let solved = Array(0 ..< layout.cellCount)
        #expect(SlidingTileRevealLayout.meetsStartRules(solved, columns: layout.columns, rows: layout.rows) == false)
        #expect(SlidingTileRevealLayout.meetsStartRules(layout.start, columns: layout.columns, rows: layout.rows))
    }

    // MARK: - Moves

    @Test func everyMoveIsLegal() {
        for seed in UInt64(0) ..< 300 {
            let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
            var board = layout.start
            for move in layout.moves {
                let blankCell = board.firstIndex(of: layout.blankTile)!
                #expect(move.destination == blankCell, "seed \(seed): a move must go into the blank")
                #expect(board[move.source] == move.tile)
                #expect(Self.areAdjacent(move.source, move.destination, columns: layout.columns))
                board[move.destination] = move.tile
                board[move.source] = layout.blankTile
            }
        }
    }

    @Test func movesSolveThePuzzle() {
        for seed in UInt64(0) ..< 300 {
            let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
            #expect(Self.replay(layout) == Array(0 ..< layout.cellCount), "seed \(seed)")
        }
    }

    @Test func everyTileMoves() {
        for seed in UInt64(0) ..< 100 {
            let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
            let movedTiles = Set(layout.moves.map(\.tile))
            #expect(movedTiles == Set(0 ..< layout.blankTile))
        }
    }

    @Test func noMoveUndoesThePreviousMove() {
        for seed in UInt64(0) ..< 300 {
            let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
            for (previous, move) in zip(layout.moves, layout.moves.dropFirst()) {
                #expect(!(move.tile == previous.tile && move.source == previous.destination))
            }
        }
    }

    @Test func moveCountReadsWellOverABrush() {
        var counts: [Int] = []
        for seed in UInt64(0) ..< 300 {
            counts.append(SlidingTileRevealLayout(size: Self.phoneSize, seed: seed).moves.count)
        }
        // About one move per second in a 2 minute brush. Not so many that a slide becomes a blur.
        #expect(counts.min()! >= 30)
        #expect(counts.max()! <= 200)
    }

    // MARK: - Progress

    @Test(arguments: seeds, durations)
    func progressZeroShowsTheScrambledPuzzle(seed: UInt64, duration: TimeInterval) {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
        let frame = layout.frame(progress: 0, duration: duration)
        #expect(frame.board == layout.start)
        #expect(frame.slidingTile == nil)
        #expect(frame.lastTileOpacity == 0)
        #expect(layout.completedMoveCount(progress: 0, duration: duration) == 0)
    }

    @Test(arguments: seeds, durations)
    func progressOneShowsTheSolvedImage(seed: UInt64, duration: TimeInterval) {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: seed)
        let frame = layout.frame(progress: 1, duration: duration)
        #expect(frame.board == Array(0 ..< layout.cellCount))
        #expect(frame.slidingTile == nil)
        #expect(frame.lastTileOpacity == 1)
        #expect(frame.isSolved)
    }

    @Test(arguments: durations)
    func completedMoveCountIsMonotonic(duration: TimeInterval) {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: 11)
        let steps = 20_000
        var previous = 0
        var previousOpacity = 0.0
        for step in 0 ... steps {
            let progress = Double(step) / Double(steps)
            let count = layout.completedMoveCount(progress: progress, duration: duration)
            let opacity = layout.frame(progress: progress, duration: duration).lastTileOpacity
            #expect(count >= previous)
            #expect(count <= previous + 1, "a frame must not skip a move")
            #expect(opacity >= previousOpacity)
            previous = count
            previousOpacity = opacity
        }
        #expect(previous == layout.moves.count)
    }

    @Test(arguments: durations)
    func scrubbingBackwardGivesTheSameFrame(duration: TimeInterval) {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: 5)
        let progresses = stride(from: 0.0, through: 1.0, by: 0.013).map { $0 }
        let forward = progresses.map { layout.frame(progress: $0, duration: duration) }
        let backward = progresses.reversed().map { layout.frame(progress: $0, duration: duration) }
        #expect(forward == backward.reversed())
    }

    @Test(arguments: durations)
    func activeMoveSlidesSmoothly(duration: TimeInterval) {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: 21)
        let index = layout.moves.count / 2
        let start = layout.startProgress(ofMove: index, duration: duration)
        let window = layout.slideWindow(duration: duration)
        let quarter = layout.frame(progress: start + window * 0.25, duration: duration)
        let half = layout.frame(progress: start + window * 0.5, duration: duration)
        #expect(quarter.slidingTile?.tile == layout.moves[index].tile)
        #expect(half.slidingTile?.tile == layout.moves[index].tile)
        // Ease in and out: a quarter of the time is less than a quarter of the distance.
        #expect(quarter.slidingTile!.fraction < 0.25)
        #expect(abs(half.slidingTile!.fraction - 0.5) < 1e-9)
        // During the slide, the board shows the tile still in its old cell.
        #expect(half.board[layout.moves[index].source] == layout.moves[index].tile)
    }

    @Test(arguments: durations)
    func allMovesEndBeforeTheLastTileFadesIn(duration: TimeInterval) {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: 8)
        let fadeWindow = SlidingTileRevealLayout.lastTileFadeWindow(duration: duration)
        let lastStart = layout.startProgress(ofMove: layout.moves.count - 1, duration: duration)
        #expect(lastStart + layout.slideWindow(duration: duration) <= 1 - fadeWindow + 1e-12)
        let beforeFade = layout.frame(progress: 1 - fadeWindow, duration: duration)
        #expect(beforeFade.isSolvedExceptLastTile)
        #expect(beforeFade.lastTileOpacity == 0)
        let midFade = layout.frame(progress: 1 - fadeWindow / 2, duration: duration)
        #expect(midFade.lastTileOpacity > 0 && midFade.lastTileOpacity < 1)
    }

    @Test func slideWindowScalesWithTheDurationButFitsTheSlot() {
        let layout = SlidingTileRevealLayout(size: Self.phoneSize, seed: 3)
        let longSlide = layout.slideWindow(duration: 120)
        #expect(abs(longSlide - SlidingTileRevealLayout.slideDuration / 120) < 1e-12)
        #expect(layout.slideWindow(duration: 5) <= layout.moveSlot(duration: 5) + 1e-12)
        #expect(layout.slideWindow(duration: 0) == layout.moveSlot(duration: 0))
        let invalidFade = SlidingTileRevealLayout.lastTileFadeWindow(duration: .nan)
        #expect(invalidFade == SlidingTileRevealLayout.maximumLastTileFadeWindow)
    }

    // MARK: - Helpers

    private static func replay(_ layout: SlidingTileRevealLayout) -> [Int] {
        var board = layout.start
        for move in layout.moves {
            board[move.destination] = move.tile
            board[move.source] = layout.blankTile
        }
        return board
    }

    private static func areAdjacent(_ first: Int, _ second: Int, columns: Int) -> Bool {
        let rowDistance = abs(first / columns - second / columns)
        let columnDistance = abs(first % columns - second % columns)
        return rowDistance + columnDistance == 1
    }

    /// Counts tile pairs that are neighbors at home and also sit side by side the same way in `board`.
    private static func correctNeighborPairs(_ board: [Int], layout: SlidingTileRevealLayout) -> Int {
        let columns = layout.columns
        var cellOfTile = [Int](repeating: 0, count: board.count)
        for (cell, tile) in board.enumerated() {
            cellOfTile[tile] = cell
        }
        var count = 0
        for tile in 0 ..< layout.blankTile {
            let cell = cellOfTile[tile]
            let right = tile + 1
            if tile % columns < columns - 1, right != layout.blankTile,
               cell % columns < columns - 1, cellOfTile[right] == cell + 1 {
                count += 1
            }
            let below = tile + columns
            if below < layout.blankTile, cellOfTile[below] == cell + columns {
                count += 1
            }
        }
        return count
    }
}
