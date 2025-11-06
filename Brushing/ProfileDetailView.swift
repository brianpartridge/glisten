//
//  ProfileDetailView.swift
//  Brushing
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct ProfileDetailView: View {
    let profile: Profile
    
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
    }
}

#Preview {
    NavigationStack {
        ProfileDetailView(profile: Profile(name: "Emma", brushingEvents: []))
    }
}

