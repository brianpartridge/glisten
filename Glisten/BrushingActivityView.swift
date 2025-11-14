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
        }
    }
    
    var body: some View {
        ZStack {
            // Background color
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
            
            // Background photo with reveal effect
            if let backgroundImage = backgroundImage {
                GeometryReader { geometry in
                    revealedImage(backgroundImage, in: geometry.size)
                }
                .ignoresSafeArea()
            }
            
            GeometryReader { geometry in
                let containerSize = geometry.size.width * 0.5
                
                VStack(spacing: 0) {
                    Spacer()
                    
                    // Floating content container (centered, square)
                    VStack(spacing: 12) {
                        switch state {
                        case .none:
                            EmptyView()
                            
                        case .countdown(let remaining):
                            Text("\(remaining)")
                                .font(.system(size: containerSize * 0.5, weight: .bold))
                                .foregroundColor(.blue)
                                .transition(.scale.combined(with: .opacity))
                            
                            Text("Get ready...")
                                .font(.system(size: containerSize * 0.12))
                                .fontWeight(.semibold)
                                .multilineTextAlignment(.center)
                            
                        case .brushing(_):
                            Text("🪥")
                                .font(.system(size: containerSize * 0.5))
                                .transition(.scale.combined(with: .opacity))
                            
                            Text("Brush!")
                                .font(.system(size: containerSize * 0.12))
                                .fontWeight(.semibold)
                                .multilineTextAlignment(.center)
                            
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
                        
                    case .completed:
                        saveButton
                            .padding(.horizontal, 32)
                            .padding(.bottom, 32)
                        
                    default:
                        EmptyView()
                    }
                }
            }
        }
        .overlay(
            Group {
                if showConfetti {
                    ConfettiView(centerPoint: emojiCenter)
                }
            }
        )
        .navigationTitle("Brushing Activity")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadRandomPhoto()
        }
        .onAppear {
            soundManager.preloadSounds()
            // Prevent screen from sleeping during brushing
            UIApplication.shared.isIdleTimerDisabled = true
            startCountdown()
        }
        .onDisappear {
            stopTimer()
            // Re-enable automatic sleep when leaving the view
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: state) { oldValue, newValue in
            if case .completed = newValue {
                // Re-enable automatic sleep when brushing completes
                UIApplication.shared.isIdleTimerDisabled = false
                // Delay showing confetti to ensure emoji position is captured
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    showConfetti = true
                }
            }
        }
    }
    
    // MARK: - Views
    
    private var saveButton: some View {
        Button(action: {
            saveBrushingEvent()
        }) {
            Text("Save")
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.blue)
                .cornerRadius(12)
        }
    }
    
    private func brushingTimerView(elapsed: TimeInterval) -> some View {
        VStack(spacing: 12) {
            // Progress bar
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    // Background
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.2))
                        .frame(height: 12)
                    
                    // Progress
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.blue)
                        .frame(width: geometry.size.width * min(elapsed / brushingDuration, 1.0), height: 12)
                }
            }
            .frame(height: 12)
            
            // Time labels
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
        
        // Play start sound
        soundManager.playSound(.brushingStart)
        
        let startTime = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            let elapsed = Date().timeIntervalSince(startTime)
            
            if elapsed >= brushingDuration {
                withAnimation {
                    stopTimer()
                    state = .completed
                }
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
        
        // Get random photo from album
        guard let asset = photoService.getRandomPhoto(from: albumId) else { return }
        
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
        dismiss()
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

#Preview {
    NavigationStack {
        BrushingActivityView(
            profileManager: ProfileManager(),
            profile: Profile(name: "Emma", avatarImageData: nil, brushingEvents: [])
        )
    }
}

