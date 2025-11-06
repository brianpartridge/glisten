//
//  FullscreenPhotoView.swift
//  Brushing
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import Photos

struct FullscreenPhotoView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var photoService = PhotoService()
    
    let photoIdentifier: String
    @State private var image: UIImage?
    @State private var isLoading = true
    
    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
                .onTapGesture {
                    dismiss()
                }
            
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .ignoresSafeArea()
                    .onTapGesture {
                        dismiss()
                    }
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
            Button(action: {
                dismiss()
            }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.3), radius: 4)
                    .padding()
            }
        }
        .gesture(
            DragGesture()
                .onEnded { gesture in
                    if gesture.translation.height > 100 || gesture.translation.height < -100 {
                        dismiss()
                    }
                }
        )
        .task {
            await loadFullImage()
        }
    }
    
    private func loadFullImage() async {
        print("📸 Loading fullscreen photo with identifier: \(photoIdentifier)")
        
        let authorized = await photoService.requestAuthorization()
        print("📸 Authorization status: \(authorized)")
        
        // Load high resolution image (use a large size instead of PHImageManagerMaximumSize)
        let targetSize = CGSize(width: 2000, height: 2000)
        
        if let loadedImage = await photoService.loadImage(
            for: photoIdentifier,
            targetSize: targetSize,
            contentMode: .aspectFit
        ) {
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

#Preview {
    FullscreenPhotoView(photoIdentifier: "")
}

