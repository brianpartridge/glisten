//
//  AlbumPickerView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import Photos
import GlistenCore

struct AlbumPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var photoService = RealPhotoService()

    @State private var albums: [PHAssetCollection] = []
    @State private var isAuthorized = false

    let onAlbumSelected: (String, String) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if !isAuthorized {
                    unauthorizedView
                } else if albums.isEmpty {
                    emptyView
                } else {
                    albumList
                }
            }
            .navigationTitle("Select Photo Album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .task {
                await requestAccessAndLoad()
            }
        }
    }

    private var unauthorizedView: some View {
        VStack(spacing: 20) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
                .accessibilityHidden(true)

            Text("Photo Access Required")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Please grant access to your photos to select an album for brushing photos.")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button {
                Task {
                    await requestAccessAndLoad()
                }
            } label: {
                Text("Grant Access")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.blue)
                    .cornerRadius(10)
            }
        }
    }

    private var emptyView: some View {
        VStack(spacing: 20) {
            Image(systemName: "photo.stack")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
                .accessibilityHidden(true)

            Text("No Albums Found")
                .font(.title2)
                .fontWeight(.semibold)

            VStack(alignment: .leading, spacing: 8) {
                Text("How to create an album:")
                    .font(.headline)
                Group {
                    Label("Open the Photos app", systemImage: "1.circle.fill")
                    Label("Tap the Albums tab", systemImage: "2.circle.fill")
                    Label("Tap + then New Album", systemImage: "3.circle.fill")
                    Label("Name it and add the brusher's favorite photos", systemImage: "4.circle.fill")
                    Label("Come back here and select it", systemImage: "5.circle.fill")
                }
                .font(.subheadline)
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 32)

            Button {
                if let url = URL(string: "photos-redirect://") {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Open Photos", systemImage: "arrow.up.forward.app")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.blue)
                    .cornerRadius(10)
            }
        }
    }

    private var albumList: some View {
        List {
            ForEach(albums, id: \.localIdentifier) { album in
                Button {
                    selectAlbum(album)
                } label: {
                    AlbumRow(album: album)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func requestAccessAndLoad() async {
        let authorized = await photoService.requestAuthorization()
        isAuthorized = authorized

        if authorized {
            albums = photoService.fetchUserAlbums()
        }
    }

    private func selectAlbum(_ album: PHAssetCollection) {
        let identifier = album.localIdentifier
        let title = album.localizedTitle ?? "Unknown"
        onAlbumSelected(identifier, title)
        dismiss()
    }
}

struct AlbumRow: View {
    let album: PHAssetCollection
    @State private var thumbnailImage: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            // Thumbnail
            Group {
                if let image = thumbnailImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(Color.gray.opacity(0.2))
                }
            }
            .frame(width: 60, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)

            // Album info
            VStack(alignment: .leading, spacing: 4) {
                Text(album.localizedTitle ?? "Unknown")
                    .font(.headline)

                Text("\(getAssetCount()) photos")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 4)
        // VoiceOver reads the name and the photo count as one row.
        .accessibilityElement(children: .combine)
        .task {
            await loadThumbnail()
        }
    }

    private func getAssetCount() -> Int {
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "mediaType = %d", PHAssetMediaType.image.rawValue)
        let assets = PHAsset.fetchAssets(in: album, options: fetchOptions)
        return assets.count
    }

    private func loadThumbnail() async {
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "mediaType = %d", PHAssetMediaType.image.rawValue)
        fetchOptions.fetchLimit = 1

        let assets = PHAsset.fetchAssets(in: album, options: fetchOptions)

        guard let firstAsset = assets.firstObject else { return }

        let service = RealPhotoService()
        if let data = await service.loadImageData(for: firstAsset.localIdentifier, targetWidth: 120, targetHeight: 120) {
            thumbnailImage = UIImage(data: data)
        }
    }
}

#Preview {
    AlbumPickerView { identifier, title in
        print("Selected: \(title) (\(identifier))")
    }
}
