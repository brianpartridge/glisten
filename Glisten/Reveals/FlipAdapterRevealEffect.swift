//
//  FlipAdapterRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// TEMPORARY: Wraps the original Flip views without a behavior change.
///
/// `FlipGridOverlayView` keeps `@State` and runs its own animations, so it only moves forward.
/// It ignores `seed`. It reports the end of its last tile animation through the temporary
/// `flipRevealCompleted` environment value. Phase 4 of issue #22 replaces this adapter with a pure effect.
struct FlipAdapterRevealEffect: RevealEffect {
    func makeBody(configuration: RevealConfiguration) -> some View {
        FlipAdapterView(configuration: configuration)
    }
}

private struct FlipAdapterView: View {
    let configuration: RevealConfiguration
    @Environment(\.flipRevealCompleted) private var flipRevealCompleted

    var body: some View {
        FlipGridOverlayView(
            image: configuration.image,
            progress: configuration.progress,
            size: configuration.size,
            // TEMPORARY: The tile count depends on the brush duration, as before.
            // Phase 4 of issue #22 changes it to a fixed count near 120.
            totalTiles: Int(configuration.duration),
            onAllTilesRevealed: { flipRevealCompleted?() }
        )
    }
}

// MARK: - Flip Grid Overlay View

struct FlipGridOverlayView: View {
    let image: Image
    let progress: Double
    let size: CGSize
    let totalTiles: Int
    let onAllTilesRevealed: () -> Void

    private var gridDimensions: (columns: Int, rows: Int) {
        let aspectRatio = size.width / size.height
        return GridCalculations.gridDimensions(totalTiles: totalTiles, aspectRatio: aspectRatio)
    }

    @State private var tiles: [FlipTile] = []
    @State private var revealOrder: [Int] = []
    @State private var lastRevealedCount: Int = 0
    @State private var completedFlipCount: Int = 0

    var body: some View {
        let columns = gridDimensions.columns
        let rows = gridDimensions.rows
        let tileWidth = size.width / CGFloat(columns)
        let tileHeight = size.height / CGFloat(rows)

        ZStack {
            ForEach(tiles) { tile in
                FlipTileView(
                    tile: tile,
                    tileWidth: tileWidth,
                    tileHeight: tileHeight,
                    fullImage: image,
                    fullSize: size,
                    onFlipComplete: tileFlipCompleted
                )
                .position(
                    x: CGFloat(tile.column) * tileWidth + tileWidth / 2,
                    y: CGFloat(tile.row) * tileHeight + tileHeight / 2
                )
            }
        }
        .onAppear {
            generateTiles()
        }
        .onChange(of: progress) { oldValue, newValue in
            updateRevealedTiles(for: newValue)
        }
    }

    private func tileFlipCompleted() {
        completedFlipCount += 1
        if completedFlipCount == tiles.count {
            onAllTilesRevealed()
        }
    }

    private func generateTiles() {
        let columns = gridDimensions.columns
        let rows = gridDimensions.rows

        var newTiles: [FlipTile] = []
        var id = 0

        for row in 0..<rows {
            for col in 0..<columns {
                let tile = FlipTile(
                    id: id,
                    row: row,
                    column: col,
                    isRevealed: false
                )
                newTiles.append(tile)
                id += 1
            }
        }

        tiles = newTiles
        revealOrder = Array(0..<tiles.count).shuffled()
        lastRevealedCount = 0
        completedFlipCount = 0
    }

    private func updateRevealedTiles(for progress: Double) {
        let totalTiles = tiles.count
        let targetRevealedCount = Int(Double(totalTiles) * progress)

        if progress >= 1.0 {
            for i in lastRevealedCount..<totalTiles {
                let tileIndex = revealOrder[i]
                if !tiles[tileIndex].isRevealed {
                    tiles[tileIndex].isRevealed = true
                }
            }
            lastRevealedCount = totalTiles
            return
        }

        while lastRevealedCount < targetRevealedCount && lastRevealedCount < totalTiles {
            let tileIndex = revealOrder[lastRevealedCount]
            tiles[tileIndex].isRevealed = true
            lastRevealedCount += 1
        }
    }
}

struct FlipTile: Identifiable {
    let id: Int
    let row: Int
    let column: Int
    var isRevealed: Bool
}

struct FlipTileView: View {
    let tile: FlipTile
    let tileWidth: CGFloat
    let tileHeight: CGFloat
    let fullImage: Image
    let fullSize: CGSize
    let onFlipComplete: () -> Void

    @State private var rotation: Double = 0
    @State private var showingImage: Bool = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.black)
                .frame(width: tileWidth, height: tileHeight)

            ZStack {
                Rectangle()
                    .fill(Color.black)
                    .frame(width: tileWidth, height: tileHeight)
                    .opacity(showingImage ? 0 : 1)

                if showingImage {
                    imageTile
                        .frame(width: tileWidth, height: tileHeight)
                        .clipped()
                        .scaleEffect(x: -1, y: 1)
                }
            }
            .rotation3DEffect(
                .degrees(rotation),
                axis: (x: 0, y: 1, z: 0),
                perspective: 0.5
            )
        }
        .onChange(of: tile.isRevealed) { oldValue, newValue in
            if newValue && !oldValue {
                flipTile()
            }
        }
    }

    private var imageTile: some View {
        let xOffset = -CGFloat(tile.column) * tileWidth
        let yOffset = -CGFloat(tile.row) * tileHeight

        return fullImage
            .resizable()
            .scaledToFill()
            .frame(width: fullSize.width, height: fullSize.height)
            .offset(x: xOffset + (fullSize.width - tileWidth) / 2,
                    y: yOffset + (fullSize.height - tileHeight) / 2)
    }

    private func flipTile() {
        withAnimation(.easeInOut(duration: 0.4)) {
            rotation = 90
        } completion: {
            showingImage = true
            withAnimation(.easeInOut(duration: 0.4)) {
                rotation = 180
            } completion: {
                onFlipComplete()
            }
        }
    }
}
