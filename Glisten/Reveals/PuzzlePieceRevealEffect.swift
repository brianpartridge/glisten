//
//  PuzzlePieceRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// Jigsaw pieces fly up from below the screen into place to build the photo.
///
/// The pieces and the order come from `PuzzlePieceRevealLayout(size:seed:)`. Each piece's place
/// comes from `PuzzlePieceRevealLayout.pose(of:progress:duration:)`. The effect keeps no state.
///
/// Cadence is `.everyFrame`. One flight lasts 1.2 s, which is 12 ticks at 10 Hz, so a `.tick`
/// flight steps.
///
/// Per-frame cost is in proportion to the pieces in flight, not to all pieces:
/// - Pieces at home are one `Canvas` that clips the photo to one path. It is an `Equatable` view
///   whose input is the set of pieces at home, so SwiftUI draws it again only when a piece lands.
/// - Pieces in flight are a second `Canvas`. In a 120 s brush that is about 1 piece at a time.
struct PuzzlePieceRevealEffect: RevealEffect {
    var cadence: RevealCadence { .everyFrame }

    func makeBody(configuration: RevealConfiguration) -> some View {
        let layout = PuzzlePieceRevealLayout(size: configuration.size, seed: configuration.seed)
        let framePieces = Self.framePieces(layout: layout, configuration: configuration)

        ZStack {
            HomePiecesCanvas(image: configuration.image, layout: layout, isHome: framePieces.isHome)
                .equatable()
            FlyingPiecesCanvas(image: configuration.image, layout: layout, flying: framePieces.flying)
                .equatable()
        }
        .frame(width: configuration.size.width, height: configuration.size.height)
        .clipped()
        .allowsHitTesting(false)
    }

    /// Sorts the pieces for one frame: at home, and in flight. Pieces that have not started are in neither.
    private static func framePieces(
        layout: PuzzlePieceRevealLayout,
        configuration: RevealConfiguration
    ) -> (isHome: [Bool], flying: [FlyingPiece]) {
        var isHome = [Bool](repeating: false, count: layout.pieces.count)
        var flying: [FlyingPiece] = []
        for piece in layout.pieces {
            let phase = layout.phase(of: piece, progress: configuration.progress, duration: configuration.duration)
            if phase >= 1 {
                isHome[piece.id] = true
            } else if phase > 0 {
                let pose = PuzzlePieceRevealLayout.pose(of: piece, phase: phase, rows: layout.rows)
                flying.append(FlyingPiece(piece: piece, pose: pose))
            }
        }
        return (isHome, flying)
    }
}

/// A piece in flight and its pose.
private struct FlyingPiece: Equatable {
    let piece: PuzzlePieceRevealLayout.Piece
    let pose: PuzzlePieceRevealLayout.Pose
}

/// The size of one cell and the rect that scales the image to fill the view, as `scaledToFill()` does.
private struct PuzzleGeometry {
    let cellSize: CGSize
    let imageRect: CGRect

    init(size: CGSize, imageSize: CGSize, layout: PuzzlePieceRevealLayout) {
        cellSize = CGSize(width: size.width / CGFloat(layout.columns), height: size.height / CGFloat(layout.rows))
        guard imageSize.width > 0, imageSize.height > 0 else {
            imageRect = CGRect(origin: .zero, size: size)
            return
        }
        let scale = max(size.width / imageSize.width, size.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        imageRect = CGRect(
            x: (size.width - width) / 2,
            y: (size.height - height) / 2,
            width: width,
            height: height
        )
    }

    /// The home rect of a piece's cell, without the tabs.
    func cellRect(_ piece: PuzzlePieceRevealLayout.Piece) -> CGRect {
        CGRect(
            x: CGFloat(piece.column) * cellSize.width,
            y: CGFloat(piece.row) * cellSize.height,
            width: cellSize.width,
            height: cellSize.height
        )
    }

    func path(_ piece: PuzzlePieceRevealLayout.Piece) -> Path {
        PuzzlePieceShape(piece: piece).path(in: cellRect(piece))
    }
}

/// The pieces at home, and a faint outline of each empty place.
///
/// Its inputs are `Equatable`, so SwiftUI skips it while no piece lands.
private struct HomePiecesCanvas: View, Equatable {
    let image: Image
    let layout: PuzzlePieceRevealLayout
    let isHome: [Bool]

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            let resolved = context.resolve(image)
            let geometry = PuzzleGeometry(size: size, imageSize: resolved.size, layout: layout)

            if isHome.allSatisfy({ $0 }) {
                // One plain draw at the end, so no piece edge shows.
                context.draw(resolved, in: geometry.imageRect)
                return
            }

            var homePath = Path()
            var emptyPath = Path()
            for piece in layout.pieces {
                if isHome[piece.id] {
                    homePath.addPath(geometry.path(piece))
                } else {
                    emptyPath.addPath(geometry.path(piece))
                }
            }
            context.stroke(emptyPath, with: .color(.white.opacity(0.12)), lineWidth: 1)
            context.drawLayer { layer in
                layer.clip(to: homePath)
                layer.draw(resolved, in: geometry.imageRect)
            }
        }
    }
}

/// The pieces in flight, each with its part of the photo and a soft shadow.
private struct FlyingPiecesCanvas: View, Equatable {
    let image: Image
    let layout: PuzzlePieceRevealLayout
    let flying: [FlyingPiece]

    var body: some View {
        Canvas { context, size in
            guard !flying.isEmpty else { return }
            let resolved = context.resolve(image)
            let geometry = PuzzleGeometry(size: size, imageSize: resolved.size, layout: layout)
            for flyingPiece in flying {
                draw(flyingPiece, image: resolved, geometry: geometry, in: &context)
            }
        }
    }

    private func draw(
        _ flyingPiece: FlyingPiece,
        image: GraphicsContext.ResolvedImage,
        geometry: PuzzleGeometry,
        in context: inout GraphicsContext
    ) {
        let home = geometry.cellRect(flyingPiece.piece)
        let pose = flyingPiece.pose
        let offset = CGSize(
            width: (CGFloat(pose.originX) - CGFloat(flyingPiece.piece.column)) * geometry.cellSize.width,
            height: (CGFloat(pose.originY) - CGFloat(flyingPiece.piece.row)) * geometry.cellSize.height
        )
        let path = geometry.path(flyingPiece.piece)

        context.drawLayer { layer in
            // Move the home cell to the pose, and turn it around its center.
            layer.translateBy(x: home.midX + offset.width, y: home.midY + offset.height)
            layer.rotate(by: .degrees(pose.rotationDegrees))
            layer.translateBy(x: -home.midX, y: -home.midY)
            layer.addFilter(.shadow(color: .black.opacity(0.5), radius: 4, y: 2))
            layer.drawLayer { piece in
                piece.clip(to: path)
                piece.draw(image, in: geometry.imageRect)
            }
        }
    }
}

// MARK: - Piece shape

/// A jigsaw piece in a cell rect. Tabs stick out of the rect by `tabDepth` of the shorter side.
///
/// Each edge is traced clockwise. The tab curve is symmetric, so two neighbors trace the same
/// curve in opposite directions and fit with no gap.
struct PuzzlePieceShape: Shape {
    let top: PuzzlePieceRevealLayout.Edge
    let right: PuzzlePieceRevealLayout.Edge
    let bottom: PuzzlePieceRevealLayout.Edge
    let left: PuzzlePieceRevealLayout.Edge

    init(piece: PuzzlePieceRevealLayout.Piece) {
        top = piece.top
        right = piece.right
        bottom = piece.bottom
        left = piece.left
    }

    init(
        top: PuzzlePieceRevealLayout.Edge,
        right: PuzzlePieceRevealLayout.Edge,
        bottom: PuzzlePieceRevealLayout.Edge,
        left: PuzzlePieceRevealLayout.Edge
    ) {
        self.top = top
        self.right = right
        self.bottom = bottom
        self.left = left
    }

    func path(in rect: CGRect) -> Path {
        let depth = min(rect.width, rect.height) * CGFloat(PuzzlePieceRevealLayout.tabDepth)
        let topLeft = CGPoint(x: rect.minX, y: rect.minY)
        let topRight = CGPoint(x: rect.maxX, y: rect.minY)
        let bottomRight = CGPoint(x: rect.maxX, y: rect.maxY)
        let bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)

        var path = Path()
        path.move(to: topLeft)
        EdgeLine(start: topLeft, end: topRight, outward: CGVector(dx: 0, dy: -1), depth: depth)
            .add(top, to: &path)
        EdgeLine(start: topRight, end: bottomRight, outward: CGVector(dx: 1, dy: 0), depth: depth)
            .add(right, to: &path)
        EdgeLine(start: bottomRight, end: bottomLeft, outward: CGVector(dx: 0, dy: 1), depth: depth)
            .add(bottom, to: &path)
        EdgeLine(start: bottomLeft, end: topLeft, outward: CGVector(dx: -1, dy: 0), depth: depth)
            .add(left, to: &path)
        path.closeSubpath()
        return path
    }
}

/// One cubic segment of the tab outline in edge units: `x` along the edge from 0 to 1, and `y`
/// out of the piece as a part of the tab depth.
private struct TabSegment {
    let control1: CGPoint
    let control2: CGPoint
    let end: CGPoint

    /// The tab outline. It starts at (0.34, 0) and is symmetric about `x = 0.5`.
    static let outline = [
        TabSegment(control1: CGPoint(x: 0.4, y: 0), control2: CGPoint(x: 0.42, y: 0.23), end: CGPoint(x: 0.4, y: 0.45)),
        TabSegment(control1: CGPoint(x: 0.36, y: 0.77), control2: CGPoint(x: 0.4, y: 1), end: CGPoint(x: 0.5, y: 1)),
        TabSegment(control1: CGPoint(x: 0.6, y: 1), control2: CGPoint(x: 0.64, y: 0.77), end: CGPoint(x: 0.6, y: 0.45)),
        TabSegment(control1: CGPoint(x: 0.58, y: 0.23), control2: CGPoint(x: 0.6, y: 0), end: CGPoint(x: 0.66, y: 0))
    ]
}

/// One side of a piece, traced clockwise from `start` to `end`.
private struct EdgeLine {
    let start: CGPoint
    let end: CGPoint
    /// The unit direction out of the piece.
    let outward: CGVector
    /// How far a tab sticks out, in points.
    let depth: CGFloat

    func add(_ edge: PuzzlePieceRevealLayout.Edge, to path: inout Path) {
        let sign: CGFloat
        switch edge {
        case .flat:
            path.addLine(to: end)
            return
        case .tab: sign = 1
        case .blank: sign = -1
        }
        path.addLine(to: point(CGPoint(x: 0.34, y: 0), sign: sign))
        for segment in TabSegment.outline {
            path.addCurve(
                to: point(segment.end, sign: sign),
                control1: point(segment.control1, sign: sign),
                control2: point(segment.control2, sign: sign)
            )
        }
        path.addLine(to: end)
    }

    /// A point in edge units, mapped to the view.
    private func point(_ unit: CGPoint, sign: CGFloat) -> CGPoint {
        let height = depth * sign * unit.y
        return CGPoint(
            x: start.x + (end.x - start.x) * unit.x + outward.dx * height,
            y: start.y + (end.y - start.y) * unit.x + outward.dy * height
        )
    }
}

#if DEBUG
#Preview("Piece shapes") {
    let edges: [PuzzlePieceRevealLayout.Edge] = [.tab, .blank, .flat]
    return VStack(spacing: 24) {
        ForEach(edges.indices, id: \.self) { index in
            PuzzlePieceShape(top: edges[index], right: .tab, bottom: .blank, left: edges[(index + 1) % 3])
                .fill(Color.orange)
                .frame(width: 100, height: 100)
        }
    }
    .padding(40)
}
#endif
