//
//  ProfileDetailView.swift
//  Brushing
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct ProfileDetailView: View {
    @ObservedObject var profileManager: ProfileManager
    @State private var profile: Profile
    @State private var showingEditProfile = false
    @State private var navigateToBrushingActivity = false
    
    var onProfileDeleted: (() -> Void)?
    
    // Computed property for recent events (5 most recent, reverse chronological)
    private var recentBrushingEvents: [BrushingEvent] {
        Array(profile.brushingEvents.sorted(by: { $0.timestamp > $1.timestamp }).prefix(5))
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
                            .foregroundColor(.blue)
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
                        .background(Color.blue)
                        .cornerRadius(16)
                }
                .padding(.horizontal, 32)
                
                // Recent Brushing Section
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Recent Brushing")
                            .font(.title2)
                            .fontWeight(.semibold)
                        
                        Text("(\(profile.brushingEvents.count))")
                            .font(.title3)
                            .foregroundColor(.secondary)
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
                                BrushingEventRow(event: event)
                                
                                if event.id != recentBrushingEvents.last?.id {
                                    Divider()
                                        .padding(.leading, 32)
                                }
                            }
                        }
                        .background(Color(.systemBackground))
                        .cornerRadius(12)
                        .padding(.horizontal, 32)
                    }
                }
                
                Spacer()
            }
        }
        .navigationTitle(profile.name)
        .navigationBarTitleDisplayMode(.inline)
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
    }
    
    private func refreshProfile() {
        // Refresh the profile from the manager to get updated brushing events
        if let updatedProfile = profileManager.getProfile(by: profile.id) {
            profile = updatedProfile
        }
    }
}

// MARK: - Brushing Event Row

struct BrushingEventRow: View {
    let event: BrushingEvent
    
    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: event.timestamp)
    }
    
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundColor(.green)
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Brushed")
                    .font(.headline)
                
                Text(formattedDate)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 12)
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

