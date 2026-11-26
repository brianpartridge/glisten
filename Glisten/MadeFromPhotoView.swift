//
//  MadeFromPhotoView.swift
//  Glisten
//

import GlistenCore
import SwiftUI

/// A row on the brushing completion card for a generated image. It shows the seed photo,
/// so the child can compare it with the picture, and says when the picture is in Photos.
struct MadeFromPhotoView: View {
    let seedImageData: Data?
    let isSaved: Bool
    let containerSize: CGFloat

    private var thumbnailSize: CGFloat { containerSize * 0.28 }

    var body: some View {
        HStack(spacing: 10) {
            if let image = seedImageData.flatMap(UIImage.init(data:)) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: thumbnailSize, height: thumbnailSize)
                    .clipShape(.rect(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Made from this photo")
                    .fontWeight(.semibold)
                if isSaved {
                    Label("Saved to Photos", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
            .font(.system(size: containerSize * 0.075))
        }
        .animation(.easeInOut, value: isSaved)
        .accessibilityElement(children: .combine)
    }
}
