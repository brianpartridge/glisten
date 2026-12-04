//
//  SlidingTileSolver.swift
//  GlistenLogic
//

import Foundation

/// Solves a sliding puzzle one region at a time with breadth-first searches.
///
/// Each search tracks the blank and one to three tiles. The other tiles are not tracked, and
/// solved cells are walls. The state space is at most `cells^4`, so each search is small.
struct SlidingTileSolver {
    var board: [Int]
    let columns: Int
    let rows: Int
    var locked: [Bool]
    var blankCell: Int
    var moves: [SlidingTileRevealLayout.Move] = []

    var blank: Int { columns * rows - 1 }

    init(board: [Int], columns: Int, rows: Int) {
        self.board = board
        self.columns = columns
        self.rows = rows
        locked = [Bool](repeating: false, count: board.count)
        guard let blankCell = board.firstIndex(of: columns * rows - 1) else {
            preconditionFailure("The board has no blank tile.")
        }
        self.blankCell = blankCell
    }

    mutating func solve() {
        // The top rows: each tile but the last two, then the last two as a pair.
        for row in 0 ..< rows - 2 {
            for column in 0 ..< columns - 2 {
                place([cell(row, column)])
            }
            place([cell(row, columns - 2), cell(row, columns - 1)])
        }
        // The last two rows: each column but the last two, top and bottom as a pair.
        for column in 0 ..< columns - 2 {
            place([cell(rows - 2, column), cell(rows - 1, column)])
        }
        // The last 2 x 2 block, with the blank at home.
        place(
            [cell(rows - 2, columns - 2), cell(rows - 2, columns - 1), cell(rows - 1, columns - 2)],
            blankGoal: cell(rows - 1, columns - 1)
        )
    }

    private func cell(_ row: Int, _ column: Int) -> Int {
        row * columns + column
    }

    /// Moves each tile in `tiles` to its home (the cell with the same index), then locks those cells.
    private mutating func place(_ tiles: [Int], blankGoal: Int? = nil) {
        let path = search(tiles: tiles, blankGoal: blankGoal)
        for target in path {
            let tile = board[target]
            moves.append(.init(tile: tile, source: target, destination: blankCell))
            board[blankCell] = tile
            board[target] = blank
            blankCell = target
        }
        for tile in tiles {
            locked[tile] = true
        }
    }

    /// The shortest list of blank targets that brings each tracked tile home.
    private func search(tiles: [Int], blankGoal: Int?) -> [Int] {
        let count = board.count
        func encode(_ blank: Int, _ positions: [Int]) -> Int {
            positions.reversed().reduce(0) { $0 * count + $1 } * count + blank
        }
        func isGoal(_ blank: Int, _ positions: [Int]) -> Bool {
            positions == tiles && (blankGoal == nil || blank == blankGoal)
        }

        let startPositions = tiles.map { tile in
            guard let position = board.firstIndex(of: tile) else {
                preconditionFailure("The board has no tile \(tile).")
            }
            return position
        }
        if isGoal(blankCell, startPositions) { return [] }

        // Each visited state keeps its parent state and the blank target that reached it.
        var parents: [Int: (parent: Int, target: Int)] = [:]
        let startCode = encode(blankCell, startPositions)
        parents[startCode] = (-1, -1)
        var queue = [SearchState(blank: blankCell, positions: startPositions, code: startCode)]
        var head = 0
        while head < queue.count {
            let state = queue[head]
            head += 1
            for target in neighbors(of: state.blank) where !locked[target] {
                var positions = state.positions
                if let index = positions.firstIndex(of: target) {
                    positions[index] = state.blank
                }
                let code = encode(target, positions)
                guard parents[code] == nil else { continue }
                parents[code] = (state.code, target)
                if isGoal(target, positions) {
                    var path: [Int] = []
                    var current = code
                    while let step = parents[current], step.parent >= 0 {
                        path.append(step.target)
                        current = step.parent
                    }
                    return path.reversed()
                }
                queue.append(SearchState(blank: target, positions: positions, code: code))
            }
        }
        // Not reachable for a solvable board. The parity check in the start state guarantees this.
        assertionFailure("Sliding tile search found no path")
        return []
    }

    /// One state in a search: the blank cell, the tracked tile cells, and the state code.
    private struct SearchState {
        let blank: Int
        let positions: [Int]
        let code: Int
    }

    private func neighbors(of cell: Int) -> [Int] {
        let row = cell / columns
        let column = cell % columns
        var result: [Int] = []
        if row > 0 { result.append(cell - columns) }
        if row < rows - 1 { result.append(cell + columns) }
        if column > 0 { result.append(cell - 1) }
        if column < columns - 1 { result.append(cell + 1) }
        return result
    }
}
