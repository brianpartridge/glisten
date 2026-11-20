//
//  FlipRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// Black tiles flip one by one to show the photo.
///
/// The grid and the order come from `FlipRevealLayout(size:seed:)`. Each tile's look comes from
/// `FlipRevealLayout.phase(of:progress:duration:)` and `pose(phase:)`. The effect keeps no state.
///
/// Cadence is `.everyFrame`. One flip lasts 0.8 s, which is 8 ticks at 10 Hz, so a `.tick` flip jerks.
///
/// Per-frame cost is in proportion to the tiles in mid-flip, not to all tiles:
/// - The photo is one view under everything. A tile that is complete draws nothing of its own.
/// - All tiles that are not complete are black. One `Canvas` fills them as one path. It is an
///   `Equatable` view whose input is the set of incomplete tiles, so SwiftUI draws it again only
///   when a tile completes, not on each frame.
/// - Only tiles in mid-flip are real views. In a 120 s brush that is about 1 tile at a time.
struct FlipRevealEffect: RevealEffect {
    var cadence: RevealCadence { .everyFrame }

    func makeBody(configuration: RevealConfiguration) -> some View {
        let layout = FlipRevealLayout(size: configuration.size, seed: configuration.seed)
        let tileSize = CGSize(
            width: configuration.size.width / CGFloat(layout.columns),
            height: configuration.size.height / CGFloat(layout.rows)
        )
        let frameTiles = Self.frameTiles(layout: layout, configuration: configuration)

        ZStack(alignment: .topLeading) {
            configuration.filledImage
            CoveredTilesView(columns: layout.columns, rows: layout.rows, covered: frameTiles.covered)
                .equatable()
                .frame(width: configuration.size.width, height: configuration.size.height)
            ForEach(frameTiles.flipping) { flippingTile in
                FlipTileView(configuration: configuration, tileSize: tileSize, flippingTile: flippingTile)
            }
        }
        .frame(width: configuration.size.width, height: configuration.size.height)
        .clipped()
    }

    /// Sorts the tiles for one frame: covered (not complete) and flipping (in mid-flip).
    private static func frameTiles(
        layout: FlipRevealLayout,
        configuration: RevealConfiguration
    ) -> (covered: [Bool], flipping: [FlippingTile]) {
        var covered = [Bool](repeating: false, count: layout.tileCount)
        var flipping: [FlippingTile] = []
        for tile in layout.tiles {
            let phase = layout.phase(of: tile, progress: configuration.progress, duration: configuration.duration)
            guard phase < 1 else { continue }
            covered[tile.id] = true
            if phase > 0 {
                flipping.append(FlippingTile(tile: tile, pose: FlipRevealLayout.pose(phase: phase)))
            }
        }
        return (covered, flipping)
    }
}

/// A tile in mid-flip and its pose.
private struct FlippingTile: Identifiable {
    let tile: FlipRevealLayout.Tile
    let pose: FlipRevealLayout.Pose

    var id: Int { tile.id }
}

/// The black backs of all tiles that are not complete, drawn as one path.
///
/// Its inputs are `Equatable`, so SwiftUI skips it while the set of covered tiles does not change.
private struct CoveredTilesView: View, Equatable {
    let columns: Int
    let rows: Int
    let covered: [Bool]

    var body: some View {
        Canvas { context, size in
            let tileWidth = size.width / CGFloat(columns)
            let tileHeight = size.height / CGFloat(rows)
            var path = Path()
            for (id, isCovered) in covered.enumerated() where isCovered {
                path.addRect(CGRect(
                    x: CGFloat(id % columns) * tileWidth,
                    y: CGFloat(id / columns) * tileHeight,
                    width: tileWidth,
                    height: tileHeight
                ))
            }
            context.fill(path, with: .color(.black))
        }
        .allowsHitTesting(false)
    }
}

/// One tile in mid-flip: the black front until 90 degrees, then the mirrored photo part.
///
/// A tile in mid-flip changes on each frame, so `Equatable` inputs would not save work here.
private struct FlipTileView: View {
    let configuration: RevealConfiguration
    let tileSize: CGSize
    let flippingTile: FlippingTile

    var body: some View {
        let tile = flippingTile.tile
        let pose = flippingTile.pose
        ZStack {
            if pose.showsImage {
                imagePart(row: tile.row, column: tile.column)
                    // The mirror cancels the 180 degree turn, so the photo is not reversed.
                    .scaleEffect(x: -1, y: 1)
            } else {
                Rectangle().fill(Color.black)
            }
        }
        .frame(width: tileSize.width, height: tileSize.height)
        .rotation3DEffect(.degrees(pose.rotationDegrees), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .position(
            x: CGFloat(tile.column) * tileSize.width + tileSize.width / 2,
            y: CGFloat(tile.row) * tileSize.height + tileSize.height / 2
        )
    }

    /// The part of the full photo under this tile.
    private func imagePart(row: Int, column: Int) -> some View {
        let fullSize = configuration.size
        return configuration.filledImage
            .offset(
                x: -CGFloat(column) * tileSize.width + (fullSize.width - tileSize.width) / 2,
                y: -CGFloat(row) * tileSize.height + (fullSize.height - tileSize.height) / 2
            )
            .frame(width: tileSize.width, height: tileSize.height)
            .clipped()
    }
}
