//
//  BrushingActivityView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import Photos

// MARK: - Brushing State

enum BrushingState: Equatable {
    case none
    case countdown(remaining: Int)
    case brushing(elapsed: TimeInterval)
    case completed
}

struct BrushingActivityView: View {
    struct ViewState: Equatable, Sendable {
        var brushingState: BrushingState = .none
        var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        var imageRevealStyle: ImageRevealStyle = .bubbles
        var isPaused: Bool = false
        var showConfetti: Bool = false
        var showingFullImage: Bool = false
        var showCompletionOverlay: Bool = true
        var emojiCenter: CGPoint = .zero
        var scale: CGFloat = 1.0
        var lastScale: CGFloat = 1.0
        var offset: CGSize = .zero
        var lastOffset: CGSize = .zero
        var completionStreakMessage: String?
        var showDayCompleteOverlay: Bool = false
        var showStreakOverlay: Bool = false
        var isDayComplete: Bool = false
    }

    @State var viewModel: BrushingActivityViewModel

    private var tintColor: Color {
        (ProfileColor(rawValue: viewModel.state.profileTintColorRawValue) ?? .blue).color
    }

    @ViewBuilder
    private func revealedImage(_ image: UIImage, in size: CGSize) -> some View {
        let baseImage = Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()

        switch viewModel.state.imageRevealStyle {
        case .fade:
            let result = RevealEffectCalculations.fade(progress: viewModel.brushingProgress)
            baseImage.opacity(result.opacity)

        case .blur:
            let result = RevealEffectCalculations.blur(progress: viewModel.brushingProgress)
            baseImage.blur(radius: result.blurRadius)

        case .pixelate:
            let result = RevealEffectCalculations.pixelate(progress: viewModel.brushingProgress)
            baseImage.scaleEffect(result.scale, anchor: .center).blur(radius: result.blurRadius)

        case .zoom:
            let result = RevealEffectCalculations.zoom(progress: viewModel.brushingProgress)
            baseImage.scaleEffect(result.scale)

        case .slideUp:
            let result = RevealEffectCalculations.slideUp(progress: viewModel.brushingProgress, height: size.height)
            baseImage.offset(y: result.offsetY)

        case .slideDown:
            let result = RevealEffectCalculations.slideDown(progress: viewModel.brushingProgress, height: size.height)
            baseImage.offset(y: result.offsetY)

        case .bubbles:
            ZStack {
                let blurRadius = (1.0 - viewModel.brushingProgress) * 50.0
                baseImage.blur(radius: blurRadius)
                BubbleOverlayView(progress: viewModel.brushingProgress, size: size)
            }

        case .flip:
            FlipGridOverlayView(image: image, progress: viewModel.brushingProgress, size: size, totalTiles: Int(viewModel.brushingDuration))
        }
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()

            if let backgroundImage = viewModel.backgroundImage {
                if viewModel.state.brushingState == .completed && viewModel.state.showingFullImage {
                    ZoomableImageView(
                        image: backgroundImage,
                        scale: $viewModel.state.scale,
                        lastScale: $viewModel.state.lastScale,
                        offset: $viewModel.state.offset,
                        lastOffset: $viewModel.state.lastOffset,
                        onDismiss: {
                            viewModel.fullImageDismissed()
                        }
                    )
                    .ignoresSafeArea()
                } else {
                    GeometryReader { geometry in
                        revealedImage(backgroundImage, in: geometry.size)
                    }
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.completedImageTapped()
                    }
                }
            }

            if !(viewModel.state.brushingState == .completed && (viewModel.state.showingFullImage || !viewModel.state.showCompletionOverlay)) {
                GeometryReader { geometry in
                    let containerSize = geometry.size.width * 0.5

                    VStack(spacing: 0) {
                        Spacer()

                        if case .brushing = viewModel.state.brushingState {
                            EmptyView()
                        } else {
                            VStack(spacing: 12) {
                                switch viewModel.state.brushingState {
                                case .none:
                                    EmptyView()

                                case .countdown(let remaining):
                                    Text("\(remaining)")
                                        .font(.system(size: containerSize * 0.5, weight: .bold))
                                        .foregroundColor(tintColor)
                                        .transition(.scale.combined(with: .opacity))

                                    Text("Get ready...")
                                        .font(.system(size: containerSize * 0.12))
                                        .fontWeight(.semibold)
                                        .multilineTextAlignment(.center)

                                case .brushing(_):
                                    EmptyView()

                                case .completed:
                                    Text("🎉")
                                        .font(.system(size: containerSize * 0.5))
                                        .transition(.scale.combined(with: .opacity))
                                        .background(
                                            GeometryReader { geometry in
                                                Color.clear.onAppear {
                                                    viewModel.state.emojiCenter = CGPoint(
                                                        x: geometry.frame(in: .global).midX,
                                                        y: geometry.frame(in: .global).midY
                                                    )
                                                }
                                            }
                                        )

                                    Text("Great job!")
                                        .font(.system(size: containerSize * 0.12))
                                        .fontWeight(.semibold)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(width: containerSize, height: containerSize)
                            .glassEffect(.regular, in: .rect(cornerRadius: 24))
                            .frame(maxWidth: .infinity)
                        }

                        Spacer()

                        switch viewModel.state.brushingState {
                        case .brushing(let elapsed):
                            brushingTimerView(elapsed: elapsed)
                                .padding(.vertical, 24)
                                .padding(.horizontal, 32)
                                .glassEffect(.regular, in: .rect(cornerRadius: 24))
                                .padding(.horizontal, 24)
                                .padding(.bottom, 32)

                        default:
                            EmptyView()
                        }
                    }
                }
            }
        }
        .overlay(
            Group {
                if viewModel.state.showConfetti && viewModel.state.showCompletionOverlay && !viewModel.state.showingFullImage {
                    ConfettiView(centerPoint: viewModel.state.emojiCenter)
                }
            }
        )
        .overlay {
            if viewModel.state.showDayCompleteOverlay {
                dayCompleteOverlay
                    .transition(.opacity)
            }
        }
        .overlay {
            if viewModel.state.showStreakOverlay, let streakMessage = viewModel.state.completionStreakMessage {
                streakOverlay(message: streakMessage)
                    .transition(.opacity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .tint(tintColor)
        .task {
            await viewModel.loadPhoto()
        }
        .onAppear {
            viewModel.viewAppeared()
        }
        .onDisappear {
            viewModel.viewDisappeared()
        }
        .onChange(of: viewModel.state.brushingState) { oldValue, newValue in
            viewModel.handleBrushingStateChange(oldValue: oldValue, newValue: newValue)
        }
        .onChange(of: viewModel.state.showingFullImage) { oldValue, newValue in
            viewModel.handleFullImageChange(newValue: newValue)
        }
    }

    // MARK: - Views

    private func streakOverlay(message: String) -> some View {
        GeometryReader { geometry in
            let containerSize = geometry.size.width * 0.5
            VStack(spacing: 12) {
                Image(systemName: "flame.fill")
                    .font(.system(size: containerSize * 0.4))
                    .foregroundStyle(.orange)

                Text(message)
                    .font(.system(size: containerSize * 0.1))
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.center)
            }
            .frame(width: containerSize, height: containerSize)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }

    private var dayCompleteOverlay: some View {
        GeometryReader { geometry in
            let containerSize = geometry.size.width * 0.5
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: containerSize * 0.4))
                    .foregroundStyle(.green)

                Text("Day complete!")
                    .font(.system(size: containerSize * 0.12))
                    .fontWeight(.semibold)
            }
            .frame(width: containerSize, height: containerSize)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }

    private func brushingTimerView(elapsed: TimeInterval) -> some View {
        VStack(spacing: 12) {
            GeometryReader { geometry in
                let progress = viewModel.progressFraction(elapsed: elapsed)
                let progressWidth = geometry.size.width * progress

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.2))
                        .frame(height: 12)

                    RoundedRectangle(cornerRadius: 8)
                        .fill(tintColor)
                        .frame(width: progressWidth, height: 12)

                    Text("🪥")
                        .font(.system(size: 40))
                        .offset(x: progressWidth - 20)
                }
            }
            .frame(height: 44)

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Elapsed")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(viewModel.elapsedTimeFormatted(elapsed: elapsed))
                        .font(.title3)
                        .fontWeight(.semibold)
                }

                Spacer()

                Button(action: {
                    viewModel.pauseButtonTapped()
                }) {
                    Image(systemName: viewModel.state.isPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.system(size: 44))
                        .foregroundColor(tintColor)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("Remaining")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(viewModel.remainingTimeFormatted(elapsed: elapsed))
                        .font(.title3)
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - Confetti View

struct ConfettiView: View {
    let centerPoint: CGPoint
    @State private var confettiPieces: [ConfettiPiece] = []

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(confettiPieces) { piece in
                    Text(piece.emoji)
                        .font(.system(size: piece.size))
                        .position(x: piece.x, y: piece.y)
                        .rotationEffect(.degrees(piece.rotation))
                        .opacity(piece.opacity)
                }
            }
            .task {
                try? await Task.sleep(nanoseconds: 50_000_000)
                await MainActor.run {
                    generateConfetti(in: geometry.size)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func generateConfetti(in size: CGSize) {
        let emojis = ["🎉", "✨", "⭐️", "🌟", "💫", "🎊", "🦷"]

        confettiPieces = (0..<50).map { i in
            return ConfettiPiece(
                id: i,
                emoji: emojis.randomElement() ?? "🎉",
                x: centerPoint.x,
                y: centerPoint.y,
                size: CGFloat.random(in: 20...40),
                rotation: 0,
                opacity: 1.0
            )
        }

        for (index, _) in confettiPieces.enumerated() {
            let randomDelay = Double.random(in: 0...0.3)
            let randomDuration = Double.random(in: 1.5...2.5)

            let angle = Double.random(in: 0...(2 * .pi))
            let distance = CGFloat.random(in: 150...400)
            let endX = centerPoint.x + cos(angle) * distance
            let endY = centerPoint.y + sin(angle) * distance

            let randomRotation = Double.random(in: -720...720)

            DispatchQueue.main.asyncAfter(deadline: .now() + randomDelay) {
                withAnimation(.easeOut(duration: randomDuration)) {
                    confettiPieces[index].x = endX
                    confettiPieces[index].y = endY
                    confettiPieces[index].rotation = randomRotation
                    confettiPieces[index].opacity = 0.0
                }
            }
        }
    }
}

struct ConfettiPiece: Identifiable {
    let id: Int
    let emoji: String
    var x: CGFloat
    var y: CGFloat
    let size: CGFloat
    var rotation: Double
    var opacity: Double
}

// MARK: - Bubble Overlay View

struct BubbleOverlayView: View {
    let progress: Double
    let size: CGSize

    @State private var bubbles: [BubbleItem] = []

    var body: some View {
        ZStack {
            ForEach(bubbles) { bubble in
                Text("🫧")
                    .font(.system(size: bubble.size))
                    .position(x: bubble.x, y: bubble.y)
                    .scaleEffect(bubble.scale)
                    .opacity(bubble.opacity)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            generateBubbles()
        }
        .onChange(of: progress) { oldValue, newValue in
            updateBubbles(for: newValue)
        }
    }

    private func generateBubbles() {
        var newBubbles: [BubbleItem] = []
        let bubbleSize: CGFloat = 60

        let columns = Int(ceil(size.width / bubbleSize)) + 1
        let rows = Int(ceil(size.height / bubbleSize)) + 1

        var id = 0
        for row in 0..<rows {
            for col in 0..<columns {
                let baseX = CGFloat(col) * bubbleSize + bubbleSize / 2
                let baseY = CGFloat(row) * bubbleSize + bubbleSize / 2
                let randomOffsetX = CGFloat.random(in: -15...15)
                let randomOffsetY = CGFloat.random(in: -15...15)

                let bubble = BubbleItem(
                    id: id,
                    x: baseX + randomOffsetX,
                    y: baseY + randomOffsetY,
                    size: CGFloat.random(in: 50...70),
                    popThreshold: Double.random(in: 0...1),
                    scale: 1.0,
                    opacity: 1.0
                )
                newBubbles.append(bubble)
                id += 1
            }
        }

        bubbles = newBubbles
    }

    private func updateBubbles(for progress: Double) {
        for index in bubbles.indices {
            if progress >= 1.0 {
                withAnimation(.easeOut(duration: 0.3)) {
                    bubbles[index].scale = 0.0
                    bubbles[index].opacity = 0.0
                }
            }
            else if progress >= bubbles[index].popThreshold {
                let popWindow = 0.05
                let popProgress = min(1.0, (progress - bubbles[index].popThreshold) / popWindow)

                withAnimation(.easeOut(duration: 0.3)) {
                    bubbles[index].scale = 1.0 - popProgress
                    bubbles[index].opacity = 1.0 - popProgress
                }
            }
        }
    }
}

struct BubbleItem: Identifiable {
    let id: Int
    var x: CGFloat
    var y: CGFloat
    let size: CGFloat
    let popThreshold: Double
    var scale: CGFloat
    var opacity: Double
}

// MARK: - Flip Grid Overlay View

struct FlipGridOverlayView: View {
    let image: UIImage
    let progress: Double
    let size: CGSize
    let totalTiles: Int

    private var gridDimensions: (columns: Int, rows: Int) {
        let aspectRatio = size.width / size.height
        return GridCalculations.gridDimensions(totalTiles: totalTiles, aspectRatio: aspectRatio)
    }

    @State private var tiles: [FlipTile] = []
    @State private var revealOrder: [Int] = []
    @State private var lastRevealedCount: Int = 0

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
                    fullSize: size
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
    let fullImage: UIImage
    let fullSize: CGSize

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

        return Image(uiImage: fullImage)
            .resizable()
            .scaledToFill()
            .frame(width: fullSize.width, height: fullSize.height)
            .offset(x: xOffset + (fullSize.width - tileWidth) / 2,
                    y: yOffset + (fullSize.height - tileHeight) / 2)
    }

    private func flipTile() {
        withAnimation(.easeInOut(duration: 0.4)) {
            rotation = 90
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            showingImage = true
            withAnimation(.easeInOut(duration: 0.4)) {
                rotation = 180
            }
        }
    }
}

#Preview {
    NavigationStack {
        BrushingActivityView(viewModel: BrushingActivityViewModel(
            profileManager: ProfileManager(),
            profile: Profile(name: "Emma", avatarImageData: nil, brushingEvents: []),
            photoService: PhotoService(),
            dismiss: {}
        ))
    }
}
