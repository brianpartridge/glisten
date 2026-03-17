//
//  BrushingHistoryView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct BrushingHistoryView: View {
    struct ViewState: Equatable, Sendable {
        var totalCount: Int = 0
        var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        var longestStreak: Int = 0
        var hasEvents: Bool = false
        var shouldLoadThumbnails: Bool = false
        var selectedPhotoIdentifier: String?
        var showingFullscreenPhoto: Bool = false
    }

    @State var viewModel: BrushingHistoryViewModel

    private var tintColor: Color {
        (ProfileColor(rawValue: viewModel.state.profileTintColorRawValue) ?? .blue).color
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 24, pinnedViews: []) {
                // Summary Section
                HStack(spacing: 12) {
                    // Total count
                    VStack(spacing: 4) {
                        Text("\(viewModel.state.totalCount)")
                            .font(.system(size: 48, weight: .bold))
                            .foregroundColor(tintColor)

                        Text("Total")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.secondarySystemBackground))
                    )

                    // Longest streak
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            Image(systemName: "trophy.fill")
                                .foregroundStyle(.yellow)
                                .font(.title2)
                            Text("\(viewModel.state.longestStreak)")
                                .font(.system(size: 48, weight: .bold))
                                .foregroundColor(tintColor)
                        }

                        Text("Best Streak")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.secondarySystemBackground))
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                // Events by month
                if !viewModel.state.hasEvents {
                    VStack(spacing: 12) {
                        Image(systemName: "list.bullet.clipboard")
                            .font(.system(size: 50))
                            .foregroundColor(.secondary)

                        Text("No brushing events yet")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    ForEach(viewModel.groupedEvents, id: \.0) { monthYear, events in
                        VStack(alignment: .leading, spacing: 12) {
                            // Month/Year header
                            Text(monthYear)
                                .font(.title3)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 16)

                            // Events for this month
                            LazyVStack(spacing: 0) {
                                ForEach(events) { event in
                                    BrushingEventRow(
                                        event: event,
                                        photoService: viewModel.photoServiceForRows,
                                        onPhotoTapped: { identifier in
                                            viewModel.photoTapped(identifier: identifier)
                                        },
                                        shouldLoadThumbnail: viewModel.state.shouldLoadThumbnails
                                    )

                                    if event.id != events.last?.id {
                                        Divider()
                                            .padding(.leading, 92)
                                    }
                                }
                            }
                            .background(Color(.systemBackground))
                            .cornerRadius(12)
                            .padding(.horizontal, 16)
                        }
                    }
                }
            }
        }
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.large)
        .tint(tintColor)
        .onAppear {
            // Defer thumbnail loading until after navigation animation completes
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                viewModel.viewAppeared()
            }
        }
        .fullScreenCover(item: Binding(
            get: { viewModel.state.showingFullscreenPhoto && viewModel.state.selectedPhotoIdentifier != nil ? PhotoIdentifierWrapper(id: viewModel.state.selectedPhotoIdentifier!) : nil },
            set: { newValue in
                if newValue == nil {
                    viewModel.fullscreenPhotoDismissed()
                }
            }
        )) { wrapper in
            FullscreenPhotoView(photoIdentifier: wrapper.id)
        }
    }
}

#Preview {
    let profile = Profile(
        name: "Emma",
        avatarImageData: nil,
        brushingEvents: [
            BrushingEvent(timestamp: Date()),
            BrushingEvent(timestamp: Date().addingTimeInterval(-3600)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-86400)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-86400 * 7)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-86400 * 30)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-86400 * 60))
        ]
    )
    NavigationStack {
        BrushingHistoryView(viewModel: BrushingHistoryViewModel(profile: profile, photoService: PhotoService()))
    }
}
