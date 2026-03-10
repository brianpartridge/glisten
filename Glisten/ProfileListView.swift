//
//  ProfileListView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct ProfileListView: View {
    @State private var profileManager = ProfileManager()
    @State private var showingCreateProfile = false
    @State private var selectedProfile: Profile?
    @State private var shouldNavigateToDetail = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                if profileManager.profiles.isEmpty {
                    emptyStateView
                } else {
                    profileListView
                }
                
                NavigationLink(
                    destination: Group {
                        if let selected = selectedProfile {
                            ProfileDetailView(viewModel: ProfileDetailViewModel(
                                profileManager: profileManager,
                                profileId: selected.id,
                                photoService: PhotoService(),
                                onProfileDeleted: {
                                    shouldNavigateToDetail = false
                                }
                            ))
                        }
                    },
                    isActive: $shouldNavigateToDetail
                ) {
                    EmptyView()
                }
                .hidden()
            }
            .navigationTitle("Brushers")
            .sheet(isPresented: $showingCreateProfile) {
                ProfileCreationView(viewModel: ProfileCreationViewModel(
                    profileManager: profileManager,
                    dismiss: { showingCreateProfile = false },
                    onProfileCreated: { profile in
                        selectedProfile = profile
                        shouldNavigateToDetail = true
                    }
                ))
            }
        }
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 24) {
            Image(systemName: "person.circle")
                .font(.system(size: 80))
                .foregroundColor(.blue)
            
            Text("No Profiles Yet")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text("Create your first profile to start tracking brushing habits")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            
            Button(action: {
                showingCreateProfile = true
            }) {
                Label("Create First Profile", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.blue)
                    .cornerRadius(10)
            }
        }
    }
    
    private var profileListView: some View {
        List {
            ForEach(profileManager.profiles) { profile in
                ProfileRowView(profile: profile)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedProfile = profile
                        shouldNavigateToDetail = true
                    }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    showingCreateProfile = true
                }) {
                    Image(systemName: "plus")
                }
            }
        }
    }
}

struct ProfileRowView: View {
    let profile: Profile
    
    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                if let avatarImage = profile.avatarImage {
                    Image(uiImage: avatarImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 60, height: 60)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 60, height: 60)
                        .foregroundColor(profile.tintColor.color)
                }
                
                // Color ring indicator
                Circle()
                    .stroke(profile.tintColor.color, lineWidth: 3)
                    .frame(width: 66, height: 66)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.name)
                    .font(.headline)
                
                Text("has brushed \(profile.brushingEvents.count) times")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Image(systemName: "chevron.right")
                .foregroundColor(.secondary)
                .font(.caption)
        }
        .padding(.vertical, 8)
    }
}

#Preview {
    ProfileListView()
}

