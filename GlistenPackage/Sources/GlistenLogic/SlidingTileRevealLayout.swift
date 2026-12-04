//
//  SlidingTileRevealLayout.swift
//  GlistenLogic
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation

/// The scrambled puzzle and the move list for the Sliding Tiles reveal, built from an aspect ratio
/// and a seed.
///
/// The photo is cut into a grid. The tile whose home is the bottom-right cell is left out, so that
/// cell starts as the blank. Each tile ID is the index of its home cell.
///
/// The layout is a pure value. The same grid and seed always give the same start and moves:
/// - The start is a random solvable arrangement. No tile starts at home, and no two tiles that
///   are neighbors at home start side by side in the same relative position.
/// - The moves solve the puzzle one region at a time: the top rows tile by tile, then the last two
///   rows column by column, then the last 2 x 2 block. Each step is the shortest move list for it.
///
/// `frame(progress:duration:)` gives the board for a progress value. The moves fill the progress
/// range up to the last-tile fade. Then the left-out tile fades in at its home.
public struct SlidingTileRevealLayout: Equatable, Sendable {
    /// One tile slides from `source` into the blank at `destination`.
    public struct Move: Equatable, Sendable {
        public let tile: Int
        public let source: Int
        public let destination: Int
    }

    /// The tile in motion in one frame.
    public struct SlidingTile: Equatable, Sendable {
        public let tile: Int
        public let source: Int
        public let destination: Int
        /// The eased distance from `source` (0) to `destination` (1).
        public let fraction: Double
    }

    /// The look of the puzzle at one progress value.
    public struct Frame: Equatable, Sendable {
        /// The tile in each cell, after all complete moves. The sliding tile is still in its old cell.
        public let board: [Int]
        public let blankTile: Int
        /// The tile in mid-slide, or `nil` between slides.
        public let slidingTile: SlidingTile?
        /// The opacity of the left-out tile at its home. It is 0 until all moves are complete.
        public let lastTileOpacity: Double

        /// `true` when every tile except the left-out one is at home and no tile moves.
        public var isSolvedExceptLastTile: Bool {
            slidingTile == nil && board.enumerated().allSatisfy { $0.offset == $0.element }
        }

        /// `true` when the full image shows.
        public var isSolved: Bool {
            isSolvedExceptLastTile && lastTileOpacity >= 1
        }
    }

    /// The cell count that the grid aims for. `GridCalculations` rounds it to the aspect ratio:
    /// 3 x 6 on a phone in portrait. The tiles are near square, large enough for a child to follow,
    /// and the solve takes about 60 to 120 moves.
    public static let targetTileCount = 18
    /// The fewest columns and rows. The solver needs at least 3 of each.
    public static let minimumSide = 3
    /// The length of one slide, in seconds.
    public static let slideDuration: TimeInterval = 0.35
    /// The length of the last-tile fade, in seconds.
    public static let lastTileFadeDuration: TimeInterval = 1
    /// The largest part of the progress range that the last-tile fade uses.
    public static let maximumLastTileFadeWindow = 0.2
    /// The most random arrangements to try before the start rules are met. One arrangement in
    /// about 15 meets them, so the limit is never reached in practice.
    static let maximumScrambleAttempts = 10_000

    public let columns: Int
    public let rows: Int
    public let seed: UInt64
    /// The tile in each cell at progress 0.
    public let start: [Int]
    /// The moves that solve the puzzle, in order.
    public let moves: [Move]

    public var cellCount: Int { columns * rows }
    /// The ID of the left-out tile. Its home is the bottom-right cell.
    public var blankTile: Int { cellCount - 1 }

    /// Builds the puzzle for `size` from `seed`.
    public init(size: CGSize, seed: UInt64, targetTileCount: Int = Self.targetTileCount) {
        let aspectRatio = Double(size.width) / Double(size.height)
        let grid = Self.gridDimensions(aspectRatio: aspectRatio, targetTileCount: targetTileCount)
        self.init(columns: grid.columns, rows: grid.rows, seed: seed)
    }

    /// Builds the puzzle for a grid from `seed`. Each side is at least `minimumSide`.
    public init(columns: Int, rows: Int, seed: UInt64) {
        let columns = max(Self.minimumSide, columns)
        let rows = max(Self.minimumSide, rows)
        self.columns = columns
        self.rows = rows
        self.seed = seed

        let start = Self.scrambledStart(columns: columns, rows: rows, seed: seed)
        self.start = start

        var solver = SlidingTileSolver(board: start, columns: columns, rows: rows)
        solver.solve()
        moves = Self.removingUndos(solver.moves)
    }

    /// The grid for a width-to-height ratio.
    ///
    /// A ratio that is not a positive finite number (for example from a zero size) gives a square grid.
    public static func gridDimensions(
        aspectRatio: Double,
        targetTileCount: Int = Self.targetTileCount
    ) -> GridSize {
        let ratio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1
        let grid = GridCalculations.gridDimensions(totalTiles: max(1, targetTileCount), aspectRatio: ratio)
        return GridSize(columns: max(minimumSide, grid.columns), rows: max(minimumSide, grid.rows))
    }

    /// A column and row count.
    public struct GridSize: Equatable, Sendable {
        public let columns: Int
        public let rows: Int
    }

    // MARK: - Timing

    /// The part of the progress range that the last-tile fade uses.
    ///
    /// 1 s in a 120 s brush is 0.0083. In a 5 s brush it is 0.2.
    public static func lastTileFadeWindow(duration: TimeInterval) -> Double {
        guard duration.isFinite, duration > 0 else { return maximumLastTileFadeWindow }
        return min(maximumLastTileFadeWindow, lastTileFadeDuration / duration)
    }

    /// The part of the progress range for one move: its slide and the rest after it.
    public func moveSlot(duration: TimeInterval) -> Double {
        (1 - Self.lastTileFadeWindow(duration: duration)) / Double(max(1, moves.count))
    }

    /// The part of the progress range that one slide uses. It is never longer than a slot, so a
    /// short brush gives one continuous motion.
    public func slideWindow(duration: TimeInterval) -> Double {
        let slot = moveSlot(duration: duration)
        guard duration.isFinite, duration > 0 else { return slot }
        return min(slot, Self.slideDuration / duration)
    }

    /// The progress value where the move at `index` starts to slide.
    public func startProgress(ofMove index: Int, duration: TimeInterval) -> Double {
        Double(index) * moveSlot(duration: duration)
    }

    /// The count of moves whose slide is complete at `progress`. It never decreases as progress
    /// increases, and it is `moves.count` at progress 1.
    public func completedMoveCount(progress: Double, duration: TimeInterval) -> Int {
        guard progress < 1 else { return moves.count }
        guard progress > 0 else { return 0 }
        let slot = moveSlot(duration: duration)
        let slide = slideWindow(duration: duration)
        // The small tolerance keeps a slide that ends exactly at `progress` from a rounding error.
        let count = Int(((progress - slide) / slot + 1e-9).rounded(.down)) + 1
        return min(moves.count, max(0, count))
    }

    /// The board, the sliding tile, and the last-tile opacity at `progress`.
    public func frame(progress: Double, duration: TimeInterval) -> Frame {
        let completed = completedMoveCount(progress: progress, duration: duration)
        var board = start
        for move in moves.prefix(completed) {
            board[move.destination] = move.tile
            board[move.source] = blankTile
        }

        var slidingTile: SlidingTile?
        if completed < moves.count {
            let start = startProgress(ofMove: completed, duration: duration)
            let linear = (progress - start) / slideWindow(duration: duration)
            if linear > 0 {
                let move = moves[completed]
                slidingTile = SlidingTile(
                    tile: move.tile,
                    source: move.source,
                    destination: move.destination,
                    fraction: Self.easeInOut(min(1, linear))
                )
            }
        }

        var lastTileOpacity = 0.0
        if completed == moves.count {
            if progress >= 1 {
                lastTileOpacity = 1
            } else {
                let window = Self.lastTileFadeWindow(duration: duration)
                lastTileOpacity = Self.easeInOut(min(1, max(0, (progress - (1 - window)) / window)))
            }
        }

        return Frame(board: board, blankTile: blankTile, slidingTile: slidingTile, lastTileOpacity: lastTileOpacity)
    }

    /// A smoothstep ease-in-out: slow at both ends.
    static func easeInOut(_ value: Double) -> Double {
        value * value * (3 - 2 * value)
    }

    // MARK: - Start state

    /// The start arrangement for a grid and a seed, with no solve. `init` uses it, so a test of
    /// the start rules can check many seeds without the cost of the solver.
    static func scrambledStart(columns: Int, rows: Int, seed: UInt64) -> [Int] {
        var generator = SeededRandomNumberGenerator(seed: seed)
        var start = randomSolvableBoard(columns: columns, rows: rows, using: &generator)
        for _ in 1 ..< maximumScrambleAttempts {
            if meetsStartRules(start, columns: columns, rows: rows) { break }
            start = randomSolvableBoard(columns: columns, rows: rows, using: &generator)
        }
        return start
    }

    /// `true` when no tile is at home and no two home neighbors sit side by side as they do at home.
    /// The blank is not a tile for these rules.
    public static func meetsStartRules(_ board: [Int], columns: Int, rows: Int) -> Bool {
        let blank = columns * rows - 1
        var cellOfTile = [Int](repeating: 0, count: board.count)
        for (cell, tile) in board.enumerated() {
            if tile == cell, tile != blank { return false }
            cellOfTile[tile] = cell
        }
        for tile in 0 ..< blank {
            let cell = cellOfTile[tile]
            let right = tile + 1
            if tile % columns < columns - 1, right != blank,
               cell % columns < columns - 1, cellOfTile[right] == cell + 1 {
                return false
            }
            let below = tile + columns
            if below < blank, cellOfTile[below] == cell + columns {
                return false
            }
        }
        return true
    }

    /// A random arrangement that can be solved.
    ///
    /// An arrangement can be solved when the parity of its permutation (with the blank as a tile)
    /// equals the parity of the blank's distance from home. When it is not, two tiles swap.
    private static func randomSolvableBoard(
        columns: Int,
        rows: Int,
        using generator: inout SeededRandomNumberGenerator
    ) -> [Int] {
        let count = columns * rows
        let blank = count - 1
        var board = Array(0 ..< count)
        for index in stride(from: count - 1, to: 0, by: -1) {
            board.swapAt(index, generator.nextIndex(below: index + 1))
        }
        guard let blankCell = board.firstIndex(of: blank) else {
            preconditionFailure("A shuffle keeps each tile on the board.")
        }
        let blankDistance = (rows - 1 - blankCell / columns) + (columns - 1 - blankCell % columns)
        if permutationIsOdd(board) != !blankDistance.isMultiple(of: 2) {
            let tileCells = board.indices.filter { board[$0] != blank }
            board.swapAt(tileCells[0], tileCells[1])
        }
        return board
    }

    private static func permutationIsOdd(_ permutation: [Int]) -> Bool {
        var visited = [Bool](repeating: false, count: permutation.count)
        var transpositions = 0
        for index in permutation.indices where !visited[index] {
            var next = index
            var length = 0
            while !visited[next] {
                visited[next] = true
                next = permutation[next]
                length += 1
            }
            transpositions += length - 1
        }
        return !transpositions.isMultiple(of: 2)
    }

    /// Removes each move that the next move undoes. The end board does not change.
    private static func removingUndos(_ moves: [Move]) -> [Move] {
        var result: [Move] = []
        for move in moves {
            if let last = result.last, last.tile == move.tile, last.destination == move.source {
                result.removeLast()
            } else {
                result.append(move)
            }
        }
        return result
    }
}
