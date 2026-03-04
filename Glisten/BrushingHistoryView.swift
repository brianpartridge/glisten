//
//  BrushingHistoryView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct BrushingHistoryView: View {
    let profile: Profile
    @State private var selectedPhotoIdentifier: String?
    @State private var showingFullscreenPhoto = false
    @StateObject private var photoService = PhotoService()
    @State private var shouldLoadThumbnails = false
    
    // All brushing events in reverse chronological order
    private var allBrushingEvents: [BrushingEvent] {
        EventGrouping.sortedDescending(profile.brushingEvents)
    }

    // Group events by month/year
    private var groupedEvents: [(String, [BrushingEvent])] {
        EventGrouping.groupedByMonth(profile.brushingEvents)
    }
    
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 24, pinnedViews: []) {
                // Summary Section
                VStack(spacing: 16) {
                    // Total count
                    VStack(spacing: 4) {
                        Text("\(profile.brushingEvents.count)")
                            .font(.system(size: 60, weight: .bold))
                            .foregroundColor(profile.tintColor.color)
                        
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
                    .padding(.horizontal, 16)
                }
                .padding(.top, 16)
                
                // Events by month
                if allBrushingEvents.isEmpty {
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
                    ForEach(groupedEvents, id: \.0) { monthYear, events in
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
                                        photoService: photoService,
                                        onPhotoTapped: { identifier in
                                            selectedPhotoIdentifier = identifier
                                            showingFullscreenPhoto = true
                                        },
                                        shouldLoadThumbnail: shouldLoadThumbnails
                                    )
                                    
                                    if event.id != events.last?.id {
                                        Divider()
                                            .padding(.leading, 92) // 16 (row padding) + 60 (thumbnail) + 16 (spacing)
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
        .tint(profile.tintColor.color)
        .onAppear {
            // Defer thumbnail loading until after navigation animation completes
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                shouldLoadThumbnails = true
            }
        }
        .fullScreenCover(item: Binding(
            get: { showingFullscreenPhoto && selectedPhotoIdentifier != nil ? PhotoIdentifierWrapper(id: selectedPhotoIdentifier!) : nil },
            set: { newValue in
                showingFullscreenPhoto = (newValue != nil)
                if newValue == nil {
                    selectedPhotoIdentifier = nil
                }
            }
        )) { wrapper in
            FullscreenPhotoView(photoIdentifier: wrapper.id)
        }
    }
}

#Preview {
    NavigationStack {
        BrushingHistoryView(
            profile: Profile(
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
        )
    }
}

