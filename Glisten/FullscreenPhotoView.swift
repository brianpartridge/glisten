//
//  FullscreenPhotoView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import Photos
import GlistenCore

struct FullscreenPhotoView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var photoService = RealPhotoService()

    let photoIdentifier: String
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            if let image = image {
                ZoomableImageView(
                    image: image,
                    scale: $scale,
                    lastScale: $lastScale,
                    offset: $offset,
                    lastOffset: $lastOffset,
                    onDismiss: {
                        if scale == 1.0 {
                            dismiss()
                        }
                    }
                )
                .ignoresSafeArea()
            } else if isLoading {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.5)
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 60))
                        .foregroundColor(.white.opacity(0.6))
                        .accessibilityHidden(true)

                    Text("Photo not available")
                        .font(.headline)
                        .foregroundColor(.white.opacity(0.8))

                    Button("Dismiss") {
                        dismiss()
                    }
                    .foregroundColor(.white)
                    .padding(.top, 8)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.3), radius: 4)
                    .padding()
            }
            .accessibilityLabel("Close")
        }
        .onAppear {
            AppDelegate.orientationLock = .all
        }
        .onDisappear {
            AppDelegate.orientationLock = .portrait
            // Force orientation back to portrait
            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            }
        }
        .task {
            await loadFullImage()
        }
    }

    private func loadFullImage() async {
        print("📸 Loading fullscreen photo with identifier: \(photoIdentifier)")

        let authorized = await photoService.requestAuthorization()
        print("📸 Authorization status: \(authorized)")

        if let data = await photoService.loadImageData(for: photoIdentifier, targetWidth: 2000, targetHeight: 2000),
           let loadedImage = UIImage(data: data) {
            print("📸 Successfully loaded image: \(loadedImage.size)")
            await MainActor.run {
                image = loadedImage
                isLoading = false
            }
        } else {
            print("📸 Failed to load image")
            await MainActor.run {
                isLoading = false
            }
        }
    }
}

// MARK: - Zoomable Image View

struct ZoomableImageView: View {
    let image: UIImage
    @Binding var scale: CGFloat
    @Binding var lastScale: CGFloat
    @Binding var offset: CGSize
    @Binding var lastOffset: CGSize
    let onDismiss: () -> Void

    var body: some View {
        GeometryReader { geometry in
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scaleEffect(scale)
                .offset(offset)
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            let delta = value / lastScale
                            lastScale = value
                            scale = min(max(scale * delta, 1.0), 5.0)
                        }
                        .onEnded { _ in
                            lastScale = 1.0
                            // Reset if zoomed out fully
                            if scale <= 1.0 {
                                withAnimation(.spring()) {
                                    scale = 1.0
                                    offset = .zero
                                    lastOffset = .zero
                                }
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in
                            if scale > 1.0 {
                                offset = CGSize(
                                    width: lastOffset.width + value.translation.width,
                                    height: lastOffset.height + value.translation.height
                                )
                            }
                        }
                        .onEnded { _ in
                            lastOffset = offset
                        }
                )
                .onTapGesture(count: 2) {
                    // Double-tap to zoom
                    withAnimation(.spring()) {
                        if scale > 1.0 {
                            scale = 1.0
                            offset = .zero
                            lastOffset = .zero
                        } else {
                            scale = 2.5
                        }
                    }
                }
                .onTapGesture {
                    // Single tap to dismiss only if not zoomed
                    onDismiss()
                }
                .accessibilityLabel("Photo")
                .accessibilityAddTraits(.isImage)
                // VoiceOver has no pinch. The zoom action gives the same zoom as a double tap.
                .accessibilityZoomAction { action in
                    withAnimation(.spring()) {
                        switch action.direction {
                        case .zoomIn:
                            scale = 2.5
                        case .zoomOut:
                            scale = 1.0
                            offset = .zero
                            lastOffset = .zero
                        @unknown default:
                            break
                        }
                    }
                }
                .accessibilityAction(.escape) {
                    // Both dismiss paths close only at scale 1, so reset the zoom first.
                    scale = 1.0
                    lastScale = 1.0
                    offset = .zero
                    lastOffset = .zero
                    onDismiss()
                }
        }
    }
}

#Preview {
    FullscreenPhotoView(photoIdentifier: "")
}
