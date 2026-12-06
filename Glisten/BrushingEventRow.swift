//
//  BrushingEventRow.swift
//  Glisten
//

import GlistenCore
import SwiftUI
import UIKit

// MARK: - Brushing Event Row

struct BrushingEventRow: View {
    let event: BrushingEvent
    let photoService: any PhotoService
    let onPhotoTapped: ((String) -> Void)?
    let onDebugDelete: (() -> Void)?
    let shouldLoadThumbnail: Bool
    var timeOnly: Bool = false

    @State private var thumbnailImage: UIImage?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private var formattedDate: String {
        if timeOnly {
            return Self.timeFormatter.string(from: event.timestamp)
        }
        return Self.dateFormatter.string(from: event.timestamp)
    }

    var body: some View {
        HStack(spacing: 10) {
            if event.hasPhoto {
                Group {
                    if let thumbnail = thumbnailImage {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle()
                            .fill(Color.gray.opacity(0.2))
                            .overlay(
                                ProgressView()
                            )
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            } else if event.isStreakKeeper {
                Image(systemName: "shield.fill")
                    .font(.system(size: 44))
                    .foregroundColor(.blue)
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 52))
                    .foregroundColor(.green)
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(event.isStreakKeeper ? "Streak Keeper" : "Brushed")
                    .font(.headline)

                Text(formattedDate)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if event.hasPhoto {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
#if DEBUG
        .onLongPressGesture(minimumDuration: 0.8) {
            onDebugDelete?()
        }
#endif
        // Sync or a restore can change the photo of an event, so the photo identifiers are in
        // the key too.
        .task(id: ThumbnailKey(
            shouldLoad: shouldLoadThumbnail,
            localIdentifier: event.photoLocalIdentifier,
            cloudIdentifier: event.photoCloudIdentifier
        )) {
            thumbnailImage = nil
            if shouldLoadThumbnail, event.hasPhoto {
                await loadThumbnail()
            }
        }
    }

    private struct ThumbnailKey: Equatable {
        let shouldLoad: Bool
        let localIdentifier: String?
        let cloudIdentifier: String?
    }

    /// The photo can come from another device, so this finds its local identifier on this
    /// device first (issue #96). A cancelled load sets no image, because a newer load runs.
    private func loadThumbnail() async {
        _ = await photoService.requestAuthorization()
        guard let identifier = await photoService.photoIdentifierOnThisDevice(for: event),
              !Task.isCancelled else { return }
        let data = await photoService.loadThumbnailData(for: identifier)
        guard !Task.isCancelled, let data else { return }
        thumbnailImage = UIImage(data: data)
    }
}

// MARK: - Album check

extension View {
    /// Runs the album check of the profile screen for each new `albumCheckKey`. The album
    /// entries can name an album of another device. The check maps cloud identifiers, so it is
    /// async (issue #96).
    func albumCheck(_ viewModel: ProfileDetailViewModel) -> some View {
        task(id: viewModel.albumCheckKey) {
            await viewModel.albumCheckNeeded()
        }
    }
}
