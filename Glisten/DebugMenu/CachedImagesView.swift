//
//  CachedImagesView.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import GlistenCore
import SwiftUI

/// The images in the cache of one profile, oldest first, which is the order that brushes use.
struct CachedImagesView: View {
    @State var viewModel: CachedImagesViewModel

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        Group {
            if let images = viewModel.state.images {
                if images.isEmpty {
                    ContentUnavailableView(
                        "No Cached Images",
                        systemImage: "photo.on.rectangle",
                        description: Text("A brush makes the next image while it runs.")
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(Array(images.enumerated()), id: \.element.id) { index, image in
                                CachedImageCell(position: index + 1, image: image) {
                                    Task { await viewModel.deleteButtonTapped(imageID: image.id) }
                                }
                            }
                        }
                        .padding()
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("\(viewModel.state.profileName) Cache")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.viewAppeared() }
    }
}

private struct CachedImageCell: View {
    let position: Int
    let image: PreparedImage
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DemoImage(data: image.imageData)
            HStack {
                Text("\(position). \(image.style.title)")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .font(.caption)
                .accessibilityLabel("Delete image \(position)")
            }
            Text("\(image.imageData.count / 1_024) KB, seed \(image.seedPhotoIdentifier.prefix(8))")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

/// A square cell that fills with the image, or a gray box when the data is not an image yet.
struct DemoImage: View {
    let data: Data?

    var body: some View {
        Color.secondary.opacity(0.15)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = data.flatMap(UIImage.init(data:)) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ProgressView()
                }
            }
            .clipShape(.rect(cornerRadius: 8))
    }
}
#endif
