//
//  ProfileDetailView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct ProfileDetailView: View {
    @ObservedObject var profileManager: ProfileManager
    @State private var profile: Profile
    @State private var showingEditProfile = false
    @State private var navigateToBrushingActivity = false
    @State private var selectedPhotoIdentifier: String?
    @State private var showingFullscreenPhoto = false
    @StateObject private var photoService = PhotoService()
    
    var onProfileDeleted: (() -> Void)?

    private enum Constants {
        static let recentBrushingEventsLimit: Int = 3
    }

    // Computed property for recent events (most recent, reverse chronological)
    private var recentBrushingEvents: [BrushingEvent] {
        Array(profile.brushingEvents.sorted(by: { $0.timestamp > $1.timestamp }).prefix(Constants.recentBrushingEventsLimit))
    }

    private var hasMoreBrushingEvents: Bool {
        profile.brushingEvents.count > Constants.recentBrushingEventsLimit
    }

    init(profileManager: ProfileManager, profile: Profile, onProfileDeleted: (() -> Void)? = nil) {
        self.profileManager = profileManager
        _profile = State(initialValue: profile)
        self.onProfileDeleted = onProfileDeleted
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                // Profile Avatar
                VStack(spacing: 16) {
                    ZStack {
                        if let avatarImage = profile.avatarImage {
                            Image(uiImage: avatarImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 120, height: 120)
                                .clipShape(Circle())
                        } else {
                            Image(systemName: "person.circle.fill")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 120, height: 120)
                                .foregroundColor(profile.tintColor.color)
                        }
                        
                        // Color ring indicator
                        Circle()
                            .stroke(profile.tintColor.color, lineWidth: 4)
                            .frame(width: 128, height: 128)
                    }
                    
                    Text(profile.name)
                        .font(.title)
                        .fontWeight(.bold)
                }
                .padding(.top, 24)
                
                // Start Brushing Button
                NavigationLink(destination: BrushingActivityView(
                    profileManager: profileManager,
                    profile: profile,
                    onBrushingCompleted: {
                        refreshProfile()
                    }
                ), isActive: $navigateToBrushingActivity) {
                    EmptyView()
                }
                .hidden()
                
                Button(action: {
                    navigateToBrushingActivity = true
                }) {
                    Text("Start Brushing")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                        .background(profile.tintColor.color)
                        .cornerRadius(16)
                }
                .padding(.horizontal, 32)
                
                // Recent Brushing Section
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Recent Activity")
                            .font(.title2)
                            .fontWeight(.semibold)
                        
                        Spacer()
                        
                        if hasMoreBrushingEvents {
                            NavigationLink(destination: BrushingHistoryView(profile: profile)) {
                                Text("View All")
                                    .font(.body)
                                    .foregroundColor(profile.tintColor.color)
                            }
                        }
                    }
                    .padding(.horizontal, 32)
                    
                    if recentBrushingEvents.isEmpty {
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
                        VStack(spacing: 0) {
                            ForEach(recentBrushingEvents) { event in
                                BrushingEventRow(
                                    event: event,
                                    photoService: photoService,
                                    onPhotoTapped: { identifier in
                                        print("🎯 Setting photo identifier: \(identifier)")
                                        selectedPhotoIdentifier = identifier
                                        print("🎯 Showing fullscreen photo")
                                        showingFullscreenPhoto = true
                                    }
                                )
                                
                                if event.id != recentBrushingEvents.last?.id {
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
                
                Spacer()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .tint(profile.tintColor.color)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Edit") {
                    showingEditProfile = true
                }
            }
        }
        .sheet(isPresented: $showingEditProfile) {
            ProfileCreationView(
                profileManager: profileManager,
                existingProfile: profile,
                onProfileCreated: { updatedProfile in
                    profile = updatedProfile
                },
                onProfileDeleted: {
                    onProfileDeleted?()
                }
            )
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
    
    private func refreshProfile() {
        // Refresh the profile from the manager to get updated brushing events
        if let updatedProfile = profileManager.getProfile(by: profile.id) {
            profile = updatedProfile
        }
    }
}

// MARK: - Photo Identifier Wrapper

struct PhotoIdentifierWrapper: Identifiable {
    let id: String
}

// MARK: - Brushing Event Row

struct BrushingEventRow: View {
    let event: BrushingEvent
    let photoService: PhotoService
    let onPhotoTapped: ((String) -> Void)?
    
    @State private var thumbnailImage: UIImage?
    
    // Shared DateFormatter to avoid expensive recreation on every render
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
    
    private var formattedDate: String {
        Self.dateFormatter.string(from: event.timestamp)
    }
    
    var body: some View {
        HStack(spacing: 16) {
            // Photo thumbnail or checkmark
            if let identifier = event.photoLocalIdentifier {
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
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.green)
                    .frame(width: 60, height: 60)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Brushed")
                    .font(.headline)
                
                Text(formattedDate)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if event.photoLocalIdentifier != nil {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture {
            if let identifier = event.photoLocalIdentifier {
                print("🖼️ Row tapped with identifier: \(identifier)")
                onPhotoTapped?(identifier)
            }
        }
        .task {
            if let identifier = event.photoLocalIdentifier {
                await loadThumbnail(identifier: identifier)
            }
        }
    }
    
    private func loadThumbnail(identifier: String) async {
        _ = await photoService.requestAuthorization()
        thumbnailImage = await photoService.loadThumbnail(for: identifier)
    }
}

#Preview {
    NavigationStack {
        ProfileDetailView(
            profileManager: ProfileManager(),
            profile: Profile(
                name: "Emma",
                avatarImageData: nil,
                brushingEvents: [
                    BrushingEvent(timestamp: Date()),
                    BrushingEvent(timestamp: Date().addingTimeInterval(-3600)),
                    BrushingEvent(timestamp: Date().addingTimeInterval(-7200))
                ]
            )
        )
    }
}

