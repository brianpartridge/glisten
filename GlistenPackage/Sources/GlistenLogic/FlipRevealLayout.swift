//
//  FlipRevealLayout.swift
//  GlistenLogic
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation

/// The tile grid and the reveal order for the Flip reveal, built from an aspect ratio and a seed.
///
/// The layout is a pure value. The same aspect ratio, tile count, and seed always give the same
/// tiles. The tile count does not depend on the brush duration, so the simulator (5 s brush)
/// shows the same grid as a device (120 s brush).
/// `phase(of:progress:duration:)` and `pose(phase:)` give the look of one tile for a progress value.
public struct FlipRevealLayout: Equatable, Sendable {
    /// One tile.
    public struct Tile: Equatable, Identifiable, Sendable {
        /// `row * columns + column`.
        public let id: Int
        public let row: Int
        public let column: Int
        /// The place of this tile in the reveal order, from 0 to `tileCount - 1`.
        public let order: Int
    }

    /// The rotation and the face of a tile at one phase.
    public struct Pose: Equatable, Sendable {
        /// The rotation around the vertical axis, from 0 to 180 degrees.
        public let rotationDegrees: Double
        /// `false` shows the black front. `true` shows the image on the back, mirrored, so that
        /// the 180 degree rotation shows it the right way around.
        public let showsImage: Bool
    }

    /// The tile count that the grid aims for. `GridCalculations` rounds it to a grid that fits
    /// the aspect ratio, so the real count can be a little different (8 x 16 = 128 on a phone).
    public static let targetTileCount = 120
    /// The length of one flip, in seconds: two 0.4 s halves, as in the old animation.
    public static let flipDuration: TimeInterval = 0.8

    public let columns: Int
    public let rows: Int
    public let tiles: [Tile]
    /// The tile IDs in reveal order. It is a permutation of all tile IDs.
    public let revealOrder: [Int]

    public var tileCount: Int { tiles.count }

    /// Builds the grid for `size` from `seed`.
    public init(size: CGSize, seed: UInt64, targetTileCount: Int = Self.targetTileCount) {
        let aspectRatio = Double(size.width) / Double(size.height)
        self.init(aspectRatio: aspectRatio, seed: seed, targetTileCount: targetTileCount)
    }

    /// Builds the grid for a width-to-height ratio from `seed`.
    ///
    /// A ratio that is not a positive finite number (for example from a zero size) gives a square grid.
    public init(aspectRatio: Double, seed: UInt64, targetTileCount: Int = Self.targetTileCount) {
        let ratio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1
        let grid = GridCalculations.gridDimensions(totalTiles: max(1, targetTileCount), aspectRatio: ratio)
        columns = grid.columns
        rows = grid.rows
        let count = columns * rows

        var generator = SeededRandomNumberGenerator(seed: seed)
        var order = Array(0 ..< count)
        for index in stride(from: count - 1, to: 0, by: -1) {
            order.swapAt(index, generator.nextIndex(below: index + 1))
        }
        revealOrder = order

        var places = Array(repeating: 0, count: count)
        for (place, id) in order.enumerated() {
            places[id] = place
        }
        let columns = columns
        tiles = (0 ..< count).map { id in
            Tile(id: id, row: id / columns, column: id % columns, order: places[id])
        }
    }

    /// The part of the progress range that one flip uses.
    ///
    /// A 0.8 s flip in a 120 s brush is 0.0067. In a 5 s brush it is 0.16.
    /// The value is 1 when the duration is not a positive number or is shorter than the flip.
    public static func flipWindow(duration: TimeInterval) -> Double {
        guard duration.isFinite, duration > 0 else { return 1 }
        return min(1, flipDuration / duration)
    }

    /// The progress value where the flip of `tile` starts.
    ///
    /// The starts are spread evenly over `0 ... (1 - window)`. As in the old reveal, the first tile
    /// starts after one step, not at 0. The last tile starts at `1 - window`, so it ends at 1.
    public func startProgress(of tile: Tile, duration: TimeInterval) -> Double {
        let window = Self.flipWindow(duration: duration)
        return Double(tile.order + 1) / Double(tileCount) * (1 - window)
    }

    /// The linear phase of `tile` at `progress`, from 0 (not started) to 1 (complete).
    public func phase(of tile: Tile, progress: Double, duration: TimeInterval) -> Double {
        guard progress < 1 else { return 1 }
        let window = Self.flipWindow(duration: duration)
        let start = startProgress(of: tile, duration: duration)
        return min(1, max(0, (progress - start) / window))
    }

    /// The pose of a tile at a linear phase.
    ///
    /// The first half turns the black front from 0 to 90 degrees. At 90 degrees the face swaps
    /// to the image. The second half turns from 90 to 180 degrees. Each half uses an ease-in-out
    /// curve, as the two old `.easeInOut(duration: 0.4)` animations did.
    public static func pose(phase: Double) -> Pose {
        let phase = min(1, max(0, phase))
        if phase < 0.5 {
            return Pose(rotationDegrees: 90 * easeInOut(phase * 2), showsImage: false)
        }
        return Pose(rotationDegrees: 90 + 90 * easeInOut((phase - 0.5) * 2), showsImage: true)
    }

    /// A smoothstep ease-in-out: slow at both ends. It is near the SwiftUI `.easeInOut` curve.
    static func easeInOut(_ value: Double) -> Double {
        value * value * (3 - 2 * value)
    }
}
