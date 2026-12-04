//
//  PuzzlePieceRevealLayout.swift
//  GlistenLogic
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation

/// The jigsaw pieces and the placement order for the Puzzle Pieces reveal, built from an aspect
/// ratio and a seed.
///
/// The layout is a pure value. The same aspect ratio and seed always give the same pieces:
/// - Each shared edge has a tab on one side and a matching blank on the other. Border edges are flat.
/// - The placement order is mostly random. Sometimes a run of pieces follows: each connects to the
///   piece before it along an edge (`.edge`) or to any piece of the run (`.cluster`).
/// - Each piece flies up from below the bottom edge into its home over `travelDuration` seconds.
///
/// All positions are in cell units: x from 0 to `columns`, y from 0 to `rows`, with y down.
public struct PuzzlePieceRevealLayout: Equatable, Sendable {
    /// The shape of one piece edge.
    public enum Edge: Equatable, Sendable {
        case flat
        /// A knob that sticks out.
        case tab
        /// A socket that a neighbor's tab fills.
        case blank

        /// The shape of the same edge as the neighbor sees it.
        public var opposite: Edge {
            switch self {
            case .flat: .flat
            case .tab: .blank
            case .blank: .tab
            }
        }
    }

    /// One piece.
    public struct Piece: Equatable, Identifiable, Sendable {
        /// `row * columns + column`.
        public let id: Int
        public let row: Int
        public let column: Int
        public let top: Edge
        public let right: Edge
        public let bottom: Edge
        public let left: Edge
        /// The place of this piece in the placement order, from 0 to `pieces.count - 1`.
        public let order: Int
        /// The x position where the piece starts, below the bottom edge. From 0 to `columns - 1`.
        public let startX: Double
        /// The rotation where the piece starts. It turns to 0 as the piece arrives.
        public let startRotationDegrees: Double
    }

    /// How the pieces of a run connect.
    public enum RunKind: Hashable, Sendable {
        /// Each piece shares an edge with the piece before it.
        case edge
        /// Each piece shares an edge with some earlier piece of the run.
        case cluster
    }

    /// A group of pieces that are placed one after another and connect.
    public struct Run: Equatable, Sendable {
        public let kind: RunKind
        /// The piece IDs in placement order.
        public let pieces: [Int]
    }

    /// The place of a piece at one phase, in cell units. `originX` and `originY` are the top-left
    /// corner of the piece's cell, without the tabs.
    public struct Pose: Equatable, Sendable {
        public let originX: Double
        public let originY: Double
        public let rotationDegrees: Double
        /// `true` when the piece is at home and does not move.
        public let isHome: Bool
    }

    /// The piece count that the grid aims for. `GridCalculations` rounds it to the aspect ratio:
    /// 5 x 10 on a phone in portrait.
    public static let targetPieceCount = 48
    /// The length of one flight from below the screen to home, in seconds.
    public static let travelDuration: TimeInterval = 1.2
    /// How far a tab sticks out, as a part of the shorter cell side.
    public static let tabDepth = 0.22
    /// How far below the bottom edge a piece starts, in cells. With the tab and the start
    /// rotation, the piece is still fully hidden.
    public static let startDepth = 0.5
    /// The largest start rotation in degrees, to each side.
    public static let maximumStartRotation = 30.0
    /// The chance that the next pick starts a run instead of one random piece.
    public static let runChance = 0.15
    /// The piece counts of a run.
    public static let runLengthRange = 3 ... 5

    public let columns: Int
    public let rows: Int
    public let pieces: [Piece]
    /// The piece IDs in placement order. It is a permutation of all piece IDs.
    public let placementOrder: [Int]
    /// The runs in the placement order, each with at least 2 pieces.
    public let runs: [Run]

    /// Builds the pieces for `size` from `seed`.
    public init(size: CGSize, seed: UInt64, targetPieceCount: Int = Self.targetPieceCount) {
        let aspectRatio = Double(size.width) / Double(size.height)
        self.init(aspectRatio: aspectRatio, seed: seed, targetPieceCount: targetPieceCount)
    }

    /// Builds the pieces for a width-to-height ratio from `seed`.
    ///
    /// A ratio that is not a positive finite number (for example from a zero size) gives a square grid.
    public init(aspectRatio: Double, seed: UInt64, targetPieceCount: Int = Self.targetPieceCount) {
        let ratio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1
        let grid = GridCalculations.gridDimensions(totalTiles: max(4, targetPieceCount), aspectRatio: ratio)
        let columns = max(2, grid.columns)
        let rows = max(2, grid.rows)
        self.columns = columns
        self.rows = rows
        let count = columns * rows

        var generator = SeededRandomNumberGenerator(seed: seed)

        // The right edge of each piece but the last column, and the bottom edge of each piece but
        // the last row. The neighbor gets the opposite shape.
        var rightEdges = [Edge](repeating: .flat, count: count)
        var bottomEdges = [Edge](repeating: .flat, count: count)
        for id in 0 ..< count {
            if id % columns < columns - 1 {
                rightEdges[id] = generator.nextIndex(below: 2) == 0 ? .tab : .blank
            }
            if id / columns < rows - 1 {
                bottomEdges[id] = generator.nextIndex(below: 2) == 0 ? .tab : .blank
            }
        }

        let plan = Self.placementPlan(columns: columns, rows: rows, using: &generator)
        placementOrder = plan.order
        runs = plan.runs
        var places = [Int](repeating: 0, count: count)
        for (place, id) in plan.order.enumerated() {
            places[id] = place
        }

        var pieces: [Piece] = []
        pieces.reserveCapacity(count)
        for id in 0 ..< count {
            let row = id / columns
            let column = id % columns
            pieces.append(
                Piece(
                    id: id,
                    row: row,
                    column: column,
                    top: row > 0 ? bottomEdges[id - columns].opposite : .flat,
                    right: rightEdges[id],
                    bottom: bottomEdges[id],
                    left: column > 0 ? rightEdges[id - 1].opposite : .flat,
                    order: places[id],
                    startX: generator.next(in: 0 ... Double(columns - 1)),
                    startRotationDegrees: generator.next(in: -Self.maximumStartRotation ... Self.maximumStartRotation)
                )
            )
        }
        self.pieces = pieces
    }

    // MARK: - Placement order

    /// Picks pieces until all are placed. Each pick is one random piece, or a run.
    ///
    /// Every brush shows at least one run of 3 or more, on every grid down to the 2 x 2 minimum.
    /// To make sure, the planner first reserves 3 connected pieces. Other picks skip them. When a
    /// run of 3 or more happens by chance, the reserve is released. Otherwise, when half the pieces
    /// are placed or only reserved pieces are left, the next pick is a run that starts with the reserve.
    private static func placementPlan(
        columns: Int,
        rows: Int,
        using generator: inout SeededRandomNumberGenerator
    ) -> (order: [Int], runs: [Run]) {
        var planner = PlacementPlanner(columns: columns, rows: rows)
        let reserve = planner.reserveConnectedTriple(using: &generator)
        var runs: [Run] = []
        var hasLongRun = false
        while !planner.remaining.isEmpty {
            let available = planner.available
            let mustUseReserve = !hasLongRun && (available.isEmpty || planner.remaining.count <= columns * rows / 2)
            var start = reserve
            if !mustUseReserve {
                start = [available[generator.nextIndex(below: available.count)]]
                guard generator.nextUnitInterval() < runChance else {
                    planner.place(start[0])
                    continue
                }
            }
            let length = runLengthRange.lowerBound + generator.nextIndex(below: runLengthRange.count)
            let kind: RunKind = generator.nextIndex(below: 2) == 0 ? .edge : .cluster
            if mustUseReserve {
                planner.releaseReserve()
            }
            let run = planner.placeRun(from: start, kind: kind, length: length, using: &generator)
            if run.count >= 2 {
                runs.append(Run(kind: kind, pieces: run))
            }
            if run.count >= runLengthRange.lowerBound, !hasLongRun {
                hasLongRun = true
                planner.releaseReserve()
            }
        }
        return (planner.order, runs)
    }

    /// The placement state while the order is built.
    private struct PlacementPlanner {
        let columns: Int
        let rows: Int
        /// The unplaced piece IDs in ID order, so a random index picks the same piece on every device.
        var remaining: [Int]
        var isPlaced: [Bool]
        /// Pieces that other picks skip until the reserve is released.
        var isReserved: [Bool]
        var order: [Int] = []

        init(columns: Int, rows: Int) {
            self.columns = columns
            self.rows = rows
            remaining = Array(0 ..< columns * rows)
            isPlaced = [Bool](repeating: false, count: columns * rows)
            isReserved = [Bool](repeating: false, count: columns * rows)
        }

        /// The unplaced pieces that are not reserved, in ID order.
        var available: [Int] {
            remaining.filter { !isReserved[$0] }
        }

        /// Reserves 3 random connected pieces, ordered so each shares an edge with the one before.
        /// Every grid of at least 2 x 2 has such a group.
        mutating func reserveConnectedTriple(using generator: inout SeededRandomNumberGenerator) -> [Int] {
            let first = remaining[generator.nextIndex(below: remaining.count)]
            let firstNeighbors = unplacedNeighbors(of: first)
            let second = firstNeighbors[generator.nextIndex(below: firstNeighbors.count)]
            let secondNeighbors = unplacedNeighbors(of: second).filter { $0 != first }
            let thirdCandidates = secondNeighbors + firstNeighbors.filter { $0 != second }
            let third = thirdCandidates[generator.nextIndex(below: thirdCandidates.count)]
            // A third piece next to the first goes at the front, so the order stays an edge path.
            let triple = secondNeighbors.contains(third) ? [first, second, third] : [third, first, second]
            for id in triple {
                isReserved[id] = true
            }
            return triple
        }

        mutating func releaseReserve() {
            isReserved = [Bool](repeating: false, count: isReserved.count)
        }

        mutating func place(_ id: Int) {
            remaining.removeAll { $0 == id }
            isPlaced[id] = true
            order.append(id)
        }

        /// Places `start`, then connected pieces until the run has `length` pieces or no piece connects.
        /// `start` must be an edge path of unplaced pieces.
        mutating func placeRun(
            from start: [Int],
            kind: RunKind,
            length: Int,
            using generator: inout SeededRandomNumberGenerator
        ) -> [Int] {
            for id in start {
                place(id)
            }
            var run = start
            while run.count < length {
                let candidates: [Int]
                switch kind {
                case .edge:
                    candidates = unplacedNeighbors(of: run[run.count - 1])
                case .cluster:
                    var seen = Set<Int>()
                    candidates = run.flatMap { unplacedNeighbors(of: $0) }.filter { seen.insert($0).inserted }
                }
                guard !candidates.isEmpty else { break }
                let next = candidates[generator.nextIndex(below: candidates.count)]
                place(next)
                run.append(next)
            }
            return run
        }

        private func unplacedNeighbors(of id: Int) -> [Int] {
            let row = id / columns
            let column = id % columns
            var result: [Int] = []
            if row > 0 { result.append(id - columns) }
            if column > 0 { result.append(id - 1) }
            if column < columns - 1 { result.append(id + 1) }
            if row < rows - 1 { result.append(id + columns) }
            return result.filter { !isPlaced[$0] && !isReserved[$0] }
        }
    }

    // MARK: - Timing

    /// The part of the progress range that one flight uses.
    ///
    /// A 1.2 s flight in a 120 s brush is 0.01. In a 5 s brush it is 0.24.
    /// The value is 1 when the duration is not a positive number or is shorter than the flight.
    public static func travelWindow(duration: TimeInterval) -> Double {
        guard duration.isFinite, duration > 0 else { return 1 }
        return min(1, travelDuration / duration)
    }

    /// The progress value where the flight of `piece` starts.
    ///
    /// The starts are spread evenly over `0 ... (1 - window)`. The first piece starts at 0 and the
    /// last piece arrives at 1.
    public func startProgress(of piece: Piece, duration: TimeInterval) -> Double {
        let window = Self.travelWindow(duration: duration)
        guard pieces.count > 1 else { return 0 }
        return Double(piece.order) / Double(pieces.count - 1) * (1 - window)
    }

    /// The linear phase of `piece` at `progress`, from 0 (below the screen) to 1 (home).
    public func phase(of piece: Piece, progress: Double, duration: TimeInterval) -> Double {
        guard progress < 1 else { return 1 }
        let window = Self.travelWindow(duration: duration)
        let start = startProgress(of: piece, duration: duration)
        return min(1, max(0, (progress - start) / window))
    }

    /// The pose of `piece` at `progress`.
    public func pose(of piece: Piece, progress: Double, duration: TimeInterval) -> Pose {
        Self.pose(of: piece, phase: phase(of: piece, progress: progress, duration: duration), rows: rows)
    }

    /// The pose of `piece` at a linear phase.
    ///
    /// The piece moves in a straight line from its start below the screen to home, and its
    /// rotation turns to 0. A cubic ease-out makes it fast at first and gentle as it settles.
    public static func pose(of piece: Piece, phase: Double, rows: Int) -> Pose {
        let phase = min(1, max(0, phase))
        guard phase < 1 else {
            return Pose(originX: Double(piece.column), originY: Double(piece.row), rotationDegrees: 0, isHome: true)
        }
        let eased = easeOut(phase)
        let startY = Double(rows) + startDepth
        return Pose(
            originX: piece.startX + (Double(piece.column) - piece.startX) * eased,
            originY: startY + (Double(piece.row) - startY) * eased,
            rotationDegrees: piece.startRotationDegrees * (1 - eased),
            isHome: false
        )
    }

    /// A cubic ease-out: fast at the start and slow at the end.
    static func easeOut(_ value: Double) -> Double {
        let inverse = 1 - value
        return 1 - inverse * inverse * inverse
    }
}
