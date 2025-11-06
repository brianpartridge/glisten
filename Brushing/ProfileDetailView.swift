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
    
    var onProfileDeleted: (() -> Void)?
    
    init(profileManager: ProfileManager, profile: Profile, onProfileDeleted: (() -> Void)? = nil) {
        self.profileManager = profileManager
        _profile = State(initialValue: profile)
        self.onProfileDeleted = onProfileDeleted
    }
    
    var body: some View {
        VStack(spacing: 24) {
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
            
            Text("Profile detail screen - Coming soon!")
                .font(.body)
                .foregroundColor(.secondary)
            
            Spacer()
        }
        .padding()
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
}

#Preview {
    NavigationStack {
        ProfileDetailView(
            profileManager: ProfileManager(),
            profile: Profile(name: "Emma", avatarImageData: nil, brushingEvents: [])
        )
    }
}

