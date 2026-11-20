//
//  SlidingTileRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// A scrambled sliding tile puzzle solves itself to show the photo.
///
/// The start board and the moves come from `SlidingTileRevealLayout(size:seed:)`. Each frame comes
/// from `SlidingTileRevealLayout.frame(progress:duration:)`. The blank cell is black. When all
/// moves are complete, the left-out tile fades in at its home and the tile edges fade out.
///
/// Cadence is `.everyFrame`. One slide lasts 0.35 s, which is 3 or 4 ticks at 10 Hz, so a `.tick`
/// slide jerks.
///
/// Per-frame cost is low:
/// - The layout is built one time for each grid and seed and kept in `SlidingTileLayoutCache`.
///   The solver runs breadth-first searches, which are too slow to repeat on each frame.
/// - One `Canvas` draws all tiles. It is an `Equatable` view whose input is the frame, so SwiftUI
///   draws it again only while a tile slides or fades, not between slides.
struct SlidingTileRevealEffect: RevealEffect {
    var cadence: RevealCadence { .everyFrame }

    func makeBody(configuration: RevealConfiguration) -> some View {
        let layout = SlidingTileLayoutCache.layout(size: configuration.size, seed: configuration.seed)
        SlidingTileCanvas(
            image: configuration.image,
            columns: layout.columns,
            rows: layout.rows,
            frame: layout.frame(progress: configuration.progress, duration: configuration.duration)
        )
        .equatable()
        .frame(width: configuration.size.width, height: configuration.size.height)
    }
}

/// Keeps the last layout. A brush uses one size and one seed, so one entry is enough.
@MainActor
private enum SlidingTileLayoutCache {
    private static var layout: SlidingTileRevealLayout?

    static func layout(size: CGSize, seed: UInt64) -> SlidingTileRevealLayout {
        let grid = SlidingTileRevealLayout.gridDimensions(aspectRatio: Double(size.width / size.height))
        if let layout, layout.seed == seed, layout.columns == grid.columns, layout.rows == grid.rows {
            return layout
        }
        let newLayout = SlidingTileRevealLayout(columns: grid.columns, rows: grid.rows, seed: seed)
        layout = newLayout
        return newLayout
    }
}

/// All tiles for one frame, drawn in one `Canvas`.
private struct SlidingTileCanvas: View, Equatable {
    let image: Image
    let columns: Int
    let rows: Int
    let frame: SlidingTileRevealLayout.Frame

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .allowsHitTesting(false)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
        let resolved = context.resolve(image)
        let imageRect = Self.filledRect(imageSize: resolved.size, in: size)
        let tileSize = CGSize(width: size.width / CGFloat(columns), height: size.height / CGFloat(rows))
        let edgeOpacity = 1 - frame.lastTileOpacity

        func origin(of cell: Int) -> CGPoint {
            CGPoint(x: CGFloat(cell % columns) * tileSize.width, y: CGFloat(cell / columns) * tileSize.height)
        }

        if frame.isSolvedExceptLastTile {
            // One draw of the full image avoids seams between tiles at the end.
            context.draw(resolved, in: imageRect)
            let blankRect = CGRect(origin: origin(of: frame.blankTile), size: tileSize)
            context.fill(Path(blankRect), with: .color(.black.opacity(edgeOpacity)))
            if edgeOpacity > 0 {
                for cell in frame.board.indices {
                    strokeEdge(of: CGRect(origin: origin(of: cell), size: tileSize), opacity: edgeOpacity, in: &context)
                }
            }
            return
        }

        func drawTile(_ tile: Int, at point: CGPoint) {
            let home = origin(of: tile)
            let destination = CGRect(origin: point, size: tileSize)
            context.drawLayer { layer in
                layer.clip(to: Path(destination))
                layer.draw(resolved, in: imageRect.offsetBy(dx: point.x - home.x, dy: point.y - home.y))
            }
            strokeEdge(of: destination, opacity: edgeOpacity, in: &context)
        }

        let sliding = frame.slidingTile
        for (cell, tile) in frame.board.enumerated() where tile != frame.blankTile && tile != sliding?.tile {
            drawTile(tile, at: origin(of: cell))
        }
        if let sliding {
            let start = origin(of: sliding.source)
            let end = origin(of: sliding.destination)
            let fraction = CGFloat(sliding.fraction)
            let point = CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
            drawTile(sliding.tile, at: point)
        }
    }

    /// A thin dark edge, so each tile reads as a separate piece.
    private func strokeEdge(of rect: CGRect, opacity: Double, in context: inout GraphicsContext) {
        context.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(.black.opacity(0.6 * opacity)), lineWidth: 1)
    }

    /// The rect that scales the image to fill `size`, centered, as `scaledToFill()` does.
    private static func filledRect(imageSize: CGSize, in size: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return CGRect(origin: .zero, size: size) }
        let scale = max(size.width / imageSize.width, size.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }
}
