//
//  BrushingActivityView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Dependencies
import SwiftUI
import UIKit
import GlistenCore

struct BrushingActivityView: View {
    /// The coordinate space of the screen and of the confetti overlay.
    static let screenCoordinateSpace = "BrushingScreen"

    @State var viewModel: BrushingActivityViewModel
    /// The photo, decoded one time when the view model loads it.
    @State private var backgroundImage: UIImage?

    private var usesFloatingControl: Bool {
        viewModel.state.controlStyle == .floating
    }

    private var tintColor: Color {
        (ProfileColor(rawValue: viewModel.state.profileTintColorRawValue) ?? .blue).color
    }

    private func revealedImage(_ image: UIImage, in size: CGSize) -> some View {
        TimelineRevealView(
            style: viewModel.state.imageRevealStyle,
            image: Image(uiImage: image),
            size: size,
            seed: viewModel.state.seed,
            brushingState: viewModel.state.brushingState,
            timeline: viewModel.state.timeline
        )
    }

    @ViewBuilder
    private func staticRevealedImage(_ image: UIImage) -> some View {
        GeometryReader { geometry in
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
        }
    }

    var body: some View {
        ZStack {
            if viewModel.state.photoStatus == .unavailable {
                // No photo to reveal: show the same background as the profile screen.
                AmbientBackgroundView(accentColor: tintColor, isParallaxEnabled: false)
            } else {
                Color(uiColor: .systemBackground)
                    .ignoresSafeArea()
            }

            if let backgroundImage {
                switch viewModel.state.imagePresentation {
                case .zoomedFullImage:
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
                case .scaledFullScreenImage:
                    staticRevealedImage(backgroundImage)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.completedImageTapped()
                        }
                case .scaledFullScreenGrid:
                    GeometryReader { geometry in
                        revealedImage(backgroundImage, in: geometry.size)
                    }
                    .ignoresSafeArea()
                }
            }

            GeometryReader { geometry in
                let containerSize = geometry.size.width * 0.5

                VStack(spacing: 0) {
                    Spacer()

                    if case .countdown(let remaining) = viewModel.state.brushingState, !usesFloatingControl {
                        centerCard(containerSize: containerSize) {
                            Text("\(remaining)")
                                .font(.system(size: containerSize * 0.5, weight: .bold))
                                .foregroundColor(tintColor)
                                .transition(.scale.combined(with: .opacity))

                            Text("Get ready...")
                                .font(.system(size: containerSize * 0.12))
                                .fontWeight(.semibold)
                                .multilineTextAlignment(.center)
                        }
                    } else if viewModel.state.imagePresentation == .scaledFullScreenImage {
                        completionSummaryCard(containerSize: containerSize)
                            .transition(.scale.combined(with: .opacity))
                    }

                    Spacer()

                    if case .brushing(let elapsed) = viewModel.state.brushingState, !usesFloatingControl {
                        brushingTimerView(elapsed: elapsed)
                            .padding(.vertical, 24)
                            .padding(.horizontal, 32)
                            .glassEffect(.regular, in: .rect(cornerRadius: 24))
                            .padding(.horizontal, 24)
                            .padding(.bottom, 32)
                    }
                }

                if usesFloatingControl {
                    let frame = geometry.frame(in: .named(Self.screenCoordinateSpace))
                    FloatingBrushingControl(
                        viewModel: viewModel,
                        tintColor: tintColor,
                        bounds: CGRect(origin: .zero, size: geometry.size),
                        screenOrigin: frame.origin
                    )
                }
            }
        }
        .coordinateSpace(.named(Self.screenCoordinateSpace))
        .overlay(
            Group {
                if viewModel.state.showConfetti && viewModel.state.imagePresentation == .scaledFullScreenImage {
                    ConfettiView(centerPoint: viewModel.state.emojiCenter)
                }
            }
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            MuteWarningToolbarItem(viewModel: viewModel.muteWarningViewModel)
        }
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
        .onChange(of: viewModel.backgroundImageData, initial: true) { _, data in
            backgroundImage = data.flatMap(UIImage.init(data:))
        }
    }

    // MARK: - Views

    private func centerCard<Content: View>(containerSize: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 12) {
            content()
        }
        .frame(width: containerSize, height: containerSize)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .frame(maxWidth: .infinity)
    }

    private func completionSummaryCard(containerSize: CGFloat) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "party.popper.fill")
                .font(.system(size: containerSize * 0.35))
                .foregroundStyle(tintColor)
                .background(
                    GeometryReader { geo in
                        Color.clear.onAppear {
                            viewModel.completionCardCentered(at: CGPoint(
                                x: geo.frame(in: .global).midX,
                                y: geo.frame(in: .global).midY
                            ))
                        }
                    }
                )

            Text("Great job!")
                .font(.system(size: containerSize * 0.12))
                .fontWeight(.semibold)

            if viewModel.state.saveFailed {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("This brush was not saved.")
                        .fontWeight(.semibold)
                }
                .font(.system(size: containerSize * 0.09))
                .multilineTextAlignment(.center)
            }

            ForEach(viewModel.state.completionSummaryItems) { item in
                HStack(spacing: 6) {
                    Image(systemName: item.systemImage)
                        .foregroundStyle(completionColor(for: item.tone))
                    Text(item.text)
                        .fontWeight(.semibold)
                }
                .font(.system(size: containerSize * 0.09))
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 28)
        .frame(maxWidth: containerSize * 1.5)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .frame(maxWidth: .infinity)
    }

    private func completionColor(for tone: BrushingActivityViewModel.ViewState.CompletionTone) -> Color {
        switch tone {
        case .token: return .yellow
        case .dayComplete: return .green
        case .streak: return .orange
        }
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

                Button {
                    viewModel.pauseButtonTapped()
                } label: {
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

        confettiPieces = (0..<50).map { index in
            return ConfettiPiece(
                id: index,
                emoji: emojis.randomElement() ?? "🎉",
                x: centerPoint.x,
                y: centerPoint.y,
                size: CGFloat.random(in: 20...40),
                rotation: 0,
                opacity: 1.0
            )
        }

        for index in confettiPieces.indices {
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

// `ProfileWrites.insertForPreview` is DEBUG only.
#if DEBUG
/// Creates a brushing view model whose profile is saved in the preview database, so a
/// completed brush can save its event. `makeProfile` gets the profile id from
/// `@Dependency(\.uuid)`.
@MainActor
private func makePreviewViewModel(_ makeProfile: (UUID) -> Profile) -> BrushingActivityViewModel {
    @Dependency(\.uuid) var uuid
    let profile = makeProfile(uuid())
    // swiftlint:disable:next force_try
    try! bootstrapGlisten()
    ProfileWrites.insertForPreview(profile)
    return BrushingActivityViewModel(
        profile: profile,
        photoService: FakePhotoService(),
        dismiss: {}
    )
}

#Preview {
    @Previewable @State var viewModel = makePreviewViewModel {
        Profile(id: $0, name: "Emma", birthday: Date(), avatarImageData: nil)
    }
    NavigationStack {
        BrushingActivityView(viewModel: viewModel)
    }
}

#Preview("No photo") {
    @Previewable @State var viewModel = makePreviewViewModel {
        Profile(id: $0, name: "Emma", birthday: Date(), selectedAlbumIdentifier: nil, tintColor: .pink)
    }
    NavigationStack {
        BrushingActivityView(viewModel: viewModel)
    }
}

#Preview("No photo, dark") {
    @Previewable @State var viewModel = makePreviewViewModel {
        Profile(id: $0, name: "Emma", birthday: Date(), selectedAlbumIdentifier: nil, tintColor: .pink)
    }
    NavigationStack {
        BrushingActivityView(viewModel: viewModel)
    }
    .preferredColorScheme(.dark)
}
#endif
