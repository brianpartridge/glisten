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
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var profileManager: ProfileManager
    let profile: Profile
    
    @State private var state: BrushingState = .none
    @State private var timer: Timer?
    @State private var showConfetti: Bool = false
    @State private var emojiCenter: CGPoint = .zero
    @State private var backgroundImage: UIImage?
    @State private var selectedPhotoAsset: PHAsset?
    @StateObject private var photoService = PhotoService()
    @State private var soundManager = SoundManager()
    
    // Track which milestones have been reached to avoid duplicate sounds
    @State private var milestonesReached: Set<Int> = []
    
    // Pause state
    @State private var isPaused: Bool = false
    @State private var pausedElapsedTime: TimeInterval = 0
    @State private var backgroundObserver: NSObjectProtocol?
    
    // Full image viewing state
    @State private var showingFullImage: Bool = false
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    
    // Completion overlay state
    @State private var showCompletionOverlay: Bool = true
    
    private let countdownDuration = 3
    #if targetEnvironment(simulator)
    private let brushingDuration: TimeInterval = 5 // 5 seconds for quick local testing
    #else
    private let brushingDuration: TimeInterval = 120 // 2 minutes
    #endif

    var onBrushingCompleted: (() -> Void)?
    
    // Computed property for brushing progress (0.0 to 1.0)
    private var brushingProgress: Double {
        switch state {
        case .brushing(let elapsed):
            return min(1.0, elapsed / brushingDuration)
        case .completed:
            return 1.0
        default:
            return 0.0
        }
    }
    
    // Apply the reveal effect to the image based on the profile's style
    @ViewBuilder
    private func revealedImage(_ image: UIImage, in size: CGSize) -> some View {
        let baseImage = Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
        
        switch profile.imageRevealStyle {
        case .fade:
            // Fade in: 0% progress = invisible, 100% progress = fully visible
            baseImage
                .opacity(brushingProgress)
            
        case .blur:
            // Blur: 0% progress = max blur (50), 100% progress = no blur (0)
            let blurRadius = (1.0 - brushingProgress) * 50.0
            baseImage
                .blur(radius: blurRadius)
            
        case .pixelate:
            // Pixelate effect using low scale
            let scale = 0.05 + (brushingProgress * 0.95) // 5% to 100% scale
            baseImage
                .scaleEffect(scale, anchor: .center)
                .blur(radius: (1.0 - brushingProgress) * 3)
            
        case .zoom:
            // Zoom: starts zoomed in (2x), zooms out to normal (1x)
            let zoomScale = 2.0 - brushingProgress
            baseImage
                .scaleEffect(zoomScale)
            
        case .slideUp:
            // Slide up: image slides up from bottom
            let offset = (1.0 - brushingProgress) * size.height
            baseImage
                .offset(y: offset)
            
        case .slideDown:
            // Slide down: image slides down from top
            let offset = (1.0 - brushingProgress) * -size.height
            baseImage
                .offset(y: offset)
            
        case .bubbles:
            // Bubbles: show blured full image with bubble overlay
            ZStack {
                // Blur: 0% progress = max blur (50), 100% progress = no blur (0)
                let blurRadius = (1.0 - brushingProgress) * 50.0
                baseImage
                    .blur(radius: blurRadius)
                BubbleOverlayView(progress: brushingProgress, size: size)
            }
            
        case .flip:
            // Flip: tiles flip horizontally to reveal the image (one tile per second)
            FlipGridOverlayView(image: image, progress: brushingProgress, size: size, totalTiles: Int(brushingDuration))
        }
    }
    
    var body: some View {
        ZStack {
            // Background color
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
            
            // Background photo with reveal effect or full zoomable image
            if let backgroundImage = backgroundImage {
                if state == .completed && showingFullImage {
                    // Show full zoomable image
                    ZoomableImageView(
                        image: backgroundImage,
                        scale: $scale,
                        lastScale: $lastScale,
                        offset: $offset,
                        lastOffset: $lastOffset,
                        onDismiss: {
                            if scale == 1.0 {
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    showingFullImage = false
                                }
                            }
                        }
                    )
                    .ignoresSafeArea()
                } else {
                    // Show revealed image with tap gesture
                    GeometryReader { geometry in
                        revealedImage(backgroundImage, in: geometry.size)
                    }
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // Only toggle full image view when completed
                        if case .completed = state {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                showingFullImage = true
                            }
                        }
                    }
                }
            }
            
            // UI overlay - hide when showing full image in completed state, or after completion animation
            if !(state == .completed && (showingFullImage || !showCompletionOverlay)) {
                GeometryReader { geometry in
                    let containerSize = geometry.size.width * 0.5
                    
                    VStack(spacing: 0) {
                        Spacer()
                        
                        // Floating content container (centered, square) - hidden during brushing
                        if case .brushing = state {
                            EmptyView()
                        } else {
                            VStack(spacing: 12) {
                                switch state {
                                case .none:
                                    EmptyView()
                                    
                                case .countdown(let remaining):
                                    Text("\(remaining)")
                                        .font(.system(size: containerSize * 0.5, weight: .bold))
                                        .foregroundColor(profile.tintColor.color)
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
                                                    // Capture position immediately when emoji appears
                                                    emojiCenter = CGPoint(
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
                            .background(
                                RoundedRectangle(cornerRadius: 24)
                                    .fill(Color(uiColor: .systemBackground))
                                    .shadow(color: .black.opacity(0.2), radius: 20, x: 0, y: 10)
                                    .opacity(0.85)
                            )
                            .frame(maxWidth: .infinity)
                        }
                        
                        Spacer()
                        
                        // Bottom area - container only for timer
                        switch state {
                        case .brushing(let elapsed):
                            brushingTimerView(elapsed: elapsed)
                                .padding(.vertical, 24)
                                .padding(.horizontal, 32)
                                .background(
                                    RoundedRectangle(cornerRadius: 24)
                                        .fill(Color(uiColor: .systemBackground))
                                        .shadow(color: .black.opacity(0.2), radius: 20, x: 0, y: -10)
                                        .opacity(0.85)
                                )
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
                if showConfetti && showCompletionOverlay && !showingFullImage {
                    ConfettiView(centerPoint: emojiCenter)
                }
            }
        )
        .navigationBarTitleDisplayMode(.inline)
        .tint(profile.tintColor.color)
        .task {
            await loadRandomPhoto()
        }
        .onAppear {
            soundManager.preloadSounds()
            // Prevent screen from sleeping during brushing
            UIApplication.shared.isIdleTimerDisabled = true
            startCountdown()
            
            // Add observer for app entering background
            backgroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { _ in
                // Auto-pause when app goes to background
                if case .brushing = state, !isPaused {
                    togglePause()
                }
            }
        }
        .onDisappear {
            stopTimer()
            // Re-enable automatic sleep when leaving the view
            UIApplication.shared.isIdleTimerDisabled = false
            // Stop background music
            soundManager.stopBackgroundMusic()
            
            // Remove notification observer
            if let observer = backgroundObserver {
                NotificationCenter.default.removeObserver(observer)
                backgroundObserver = nil
            }
        }
        .onChange(of: state) { oldValue, newValue in
            if case .completed = newValue {
                // Re-enable automatic sleep when brushing completes
                UIApplication.shared.isIdleTimerDisabled = false
                // Show completion overlay initially
                showCompletionOverlay = true
                // Delay showing confetti to ensure emoji position is captured
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    showConfetti = true
                }
                // Dismiss completion overlay after confetti animation (about 3 seconds)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    withAnimation(.easeOut(duration: 0.5)) {
                        showCompletionOverlay = false
                    }
                }
                // Automatically save the brushing event
                saveBrushingEvent()
            } else {
                // Reset full image viewing when leaving completed state
                showingFullImage = false
                showCompletionOverlay = true
                scale = 1.0
                offset = .zero
                lastScale = 1.0
                lastOffset = .zero
            }
        }
        .onChange(of: showingFullImage) { oldValue, newValue in
            if !newValue {
                // Reset zoom when exiting full image mode
                scale = 1.0
                offset = .zero
                lastScale = 1.0
                lastOffset = .zero
            }
        }
    }
    
    // MARK: - Views
    
    private func brushingTimerView(elapsed: TimeInterval) -> some View {
        VStack(spacing: 12) {
            // Progress bar with toothbrush emoji
            GeometryReader { geometry in
                let progress = min(elapsed / brushingDuration, 1.0)
                let progressWidth = geometry.size.width * progress
                
                ZStack(alignment: .leading) {
                    // Background
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.2))
                        .frame(height: 12)
                    
                    // Progress
                    RoundedRectangle(cornerRadius: 8)
                        .fill(profile.tintColor.color)
                        .frame(width: progressWidth, height: 12)
                    
                    // Toothbrush emoji at the head of progress
                    Text("🪥")
                        .font(.system(size: 40))
                        .offset(x: progressWidth - 20) // Center emoji on the progress edge
                }
            }
            .frame(height: 44) // Taller to accommodate emoji
            
            // Time labels with pause/resume button
            HStack {
                // Elapsed time
                VStack(alignment: .leading, spacing: 4) {
                    Text("Elapsed")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(formatTime(elapsed))
                        .font(.title3)
                        .fontWeight(.semibold)
                }
                
                Spacer()
                
                // Pause/Resume button
                Button(action: {
                    togglePause()
                }) {
                    Image(systemName: isPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.system(size: 44))
                        .foregroundColor(profile.tintColor.color)
                }
                
                Spacer()
                
                // Remaining time
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Remaining")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(formatTime(max(0, brushingDuration - elapsed)))
                        .font(.title3)
                        .fontWeight(.semibold)
                }
            }
        }
    }
    
    // MARK: - Timer Logic
    
    private func startCountdown() {
        state = .countdown(remaining: countdownDuration)
        
        // Play tick sound for initial countdown number
        soundManager.playSound(.countdownTick)
        
        var remaining = countdownDuration
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            withAnimation {
                remaining -= 1
                
                if remaining > 0 {
                    state = .countdown(remaining: remaining)
                    // Play tick sound on each countdown
                    soundManager.playSound(.countdownTick)
                } else {
                    stopTimer()
                    startBrushing()
                }
            }
        }
    }
    
    private func startBrushing() {
        state = .brushing(elapsed: 0)
        milestonesReached = []
        isPaused = false
        pausedElapsedTime = 0
        
        // Play start sound
        soundManager.playSound(.brushingStart)
        
        // Start background music
        soundManager.startBackgroundMusic()
        
        let startTime = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [self] _ in
            // Skip timer updates when paused
            if isPaused {
                return
            }
            
            let elapsed = pausedElapsedTime + Date().timeIntervalSince(startTime)
            
            if elapsed >= brushingDuration {
                withAnimation {
                    stopTimer()
                    state = .completed
                }
                // Stop background music
                soundManager.stopBackgroundMusic()
                // Play completion sound
                soundManager.playSound(.completed)
            } else {
                state = .brushing(elapsed: elapsed)
                checkMilestones(elapsed: elapsed)
            }
        }
    }
    
    private func togglePause() {
        isPaused.toggle()
        
        if isPaused {
            // Store current elapsed time when pausing
            if case .brushing(let elapsed) = state {
                pausedElapsedTime = elapsed
            }
            // Re-enable automatic sleep when paused
            UIApplication.shared.isIdleTimerDisabled = false
            // Pause background music
            soundManager.pauseBackgroundMusic()
        } else {
            // Resume: restart timer with accumulated time
            // Prevent screen from sleeping while brushing
            UIApplication.shared.isIdleTimerDisabled = true
            // Resume background music
            soundManager.resumeBackgroundMusic()
            resumeBrushing()
        }
    }
    
    private func resumeBrushing() {
        // Keep the paused elapsed time and restart the timer
        let resumeStartTime = Date()
        let accumulatedTime = pausedElapsedTime
        
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [self] _ in
            // Skip timer updates when paused
            if isPaused {
                return
            }
            
            let elapsed = accumulatedTime + Date().timeIntervalSince(resumeStartTime)
            
            if elapsed >= brushingDuration {
                withAnimation {
                    stopTimer()
                    state = .completed
                }
                // Stop background music
                soundManager.stopBackgroundMusic()
                // Play completion sound
                soundManager.playSound(.completed)
            } else {
                state = .brushing(elapsed: elapsed)
                checkMilestones(elapsed: elapsed)
            }
        }
    }
    
    private func checkMilestones(elapsed: TimeInterval) {
        let progress = elapsed / brushingDuration
        
        // Check 1/4 milestone (25%)
        if progress >= 0.25 && !milestonesReached.contains(25) {
            milestonesReached.insert(25)
            soundManager.playSound(.quarterComplete)
        }
        
        // Check 1/2 milestone (50%)
        if progress >= 0.50 && !milestonesReached.contains(50) {
            milestonesReached.insert(50)
            soundManager.playSound(.halfComplete)
        }
        
        // Check 3/4 milestone (75%)
        if progress >= 0.75 && !milestonesReached.contains(75) {
            milestonesReached.insert(75)
            soundManager.playSound(.threeQuarterComplete)
        }
    }
    
    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
    
    private func formatTime(_ timeInterval: TimeInterval) -> String {
        let minutes = Int(timeInterval) / 60
        let seconds = Int(timeInterval) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    private func loadRandomPhoto() async {
        // Only load if profile has a selected album
        guard let albumId = profile.selectedAlbumIdentifier else { return }
        
        // Request authorization if needed
        _ = await photoService.requestAuthorization()
        
        // Collect all previously used photo identifiers from brushing history as a Set for O(1) lookup
        let usedPhotoIdentifiers = Set(profile.brushingEvents.compactMap { $0.photoLocalIdentifier })
        
        // Get random photo from album, excluding previously used ones
        guard let asset = photoService.getRandomPhoto(from: albumId, excluding: usedPhotoIdentifiers) else { return }
        
        selectedPhotoAsset = asset
        
        // Load the image
        if let image = await photoService.loadImage(
            for: asset,
            targetSize: CGSize(width: 800, height: 800),
            contentMode: .aspectFill
        ) {
            backgroundImage = image
        }
    }
    
    private func saveBrushingEvent() {
        let photoIdentifier = selectedPhotoAsset?.localIdentifier
        let newEvent = BrushingEvent(photoLocalIdentifier: photoIdentifier)
        
        // Create updated profile with new event
        var updatedProfile = profile
        updatedProfile.brushingEvents.append(newEvent)
        
        // Update in manager
        profileManager.updateProfile(updatedProfile)
        
        // Notify and dismiss
        onBrushingCompleted?()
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
                // Wait a moment to ensure we have the center point
                try? await Task.sleep(nanoseconds: 50_000_000) // 0.05 seconds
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
        
        // Animate each piece bursting outward from center
        for (index, _) in confettiPieces.enumerated() {
            let randomDelay = Double.random(in: 0...0.3)
            let randomDuration = Double.random(in: 1.5...2.5)
            
            // Calculate burst direction (radial outward from center)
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
        
        // Calculate how many bubbles we need to cover the screen
        let columns = Int(ceil(size.width / bubbleSize)) + 1
        let rows = Int(ceil(size.height / bubbleSize)) + 1
        
        var id = 0
        for row in 0..<rows {
            for col in 0..<columns {
                // Add some randomness to position
                let baseX = CGFloat(col) * bubbleSize + bubbleSize / 2
                let baseY = CGFloat(row) * bubbleSize + bubbleSize / 2
                let randomOffsetX = CGFloat.random(in: -15...15)
                let randomOffsetY = CGFloat.random(in: -15...15)
                
                let bubble = BubbleItem(
                    id: id,
                    x: baseX + randomOffsetX,
                    y: baseY + randomOffsetY,
                    size: CGFloat.random(in: 50...70),
                    popThreshold: Double.random(in: 0...1), // Random pop time for each bubble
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
            // If we're at 100%, force all bubbles to be fully popped
            if progress >= 1.0 {
                withAnimation(.easeOut(duration: 0.3)) {
                    bubbles[index].scale = 0.0
                    bubbles[index].opacity = 0.0
                }
            }
            // Check if this bubble should start popping
            else if progress >= bubbles[index].popThreshold {
                // Calculate how far past the threshold we are (0.0 to 1.0)
                // Use a small window for each bubble to pop
                let popWindow = 0.05 // Each bubble takes 5% of progress to fully pop
                let popProgress = min(1.0, (progress - bubbles[index].popThreshold) / popWindow)
                
                // Animate the pop: shrink and fade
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
    let popThreshold: Double // Progress value (0-1) when this bubble should start popping
    var scale: CGFloat
    var opacity: Double
}

// MARK: - Flip Grid Overlay View

struct FlipGridOverlayView: View {
    let image: UIImage
    let progress: Double
    let size: CGSize
    let totalTiles: Int // One tile per second of brushing duration
    
    // Calculate grid dimensions based on total tiles and aspect ratio
    private var gridDimensions: (columns: Int, rows: Int) {
        // Calculate aspect ratio of the view
        let aspectRatio = size.width / size.height
        
        // Find grid dimensions that:
        // 1. Have approximately totalTiles tiles
        // 2. Make tiles as square as possible given the aspect ratio
        // 
        // If aspectRatio = width/height, and we want square tiles:
        // columns/rows ≈ aspectRatio
        // columns * rows ≈ totalTiles
        // 
        // So: rows = sqrt(totalTiles / aspectRatio)
        //     columns = totalTiles / rows
        
        let idealRows = sqrt(Double(totalTiles) / aspectRatio)
        let rows = max(1, Int(round(idealRows)))
        let columns = max(1, Int(round(Double(totalTiles) / Double(rows))))
        
        return (columns, rows)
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
        // Create a shuffled order for revealing tiles
        revealOrder = Array(0..<tiles.count).shuffled()
        lastRevealedCount = 0
    }
    
    private func updateRevealedTiles(for progress: Double) {
        // Calculate how many tiles should be revealed based on progress
        let totalTiles = tiles.count
        let targetRevealedCount = Int(Double(totalTiles) * progress)
        
        // If we're at 100%, reveal all remaining tiles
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
        
        // Reveal new tiles up to the target count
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
            // Persistent black background - always visible to prevent white flash during flip
            Rectangle()
                .fill(Color.black)
                .frame(width: tileWidth, height: tileHeight)
            
            // Flipping content
            ZStack {
                // Black side (back of tile)
                Rectangle()
                    .fill(Color.black)
                    .frame(width: tileWidth, height: tileHeight)
                    .opacity(showingImage ? 0 : 1)
                
                // Image side (front of tile)
                // Pre-flip the image horizontally so when 3D rotation completes, it appears correct
                if showingImage {
                    imageTile
                        .frame(width: tileWidth, height: tileHeight)
                        .clipped()
                        .scaleEffect(x: -1, y: 1) // Counter the horizontal mirror from 180° Y rotation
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
        // Calculate the offset to show the correct portion of the image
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
        // Animate the flip
        withAnimation(.easeInOut(duration: 0.4)) {
            rotation = 90
        }
        
        // At 90 degrees (edge-on), switch to showing the image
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
        BrushingActivityView(
            profileManager: ProfileManager(),
            profile: Profile(name: "Emma", avatarImageData: nil, brushingEvents: [])
        )
    }
}

