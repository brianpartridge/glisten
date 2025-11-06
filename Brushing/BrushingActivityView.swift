//
//  BrushingActivityView.swift
//  Brushing
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct BrushingActivityView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var profileManager: ProfileManager
    let profile: Profile
    
    var onBrushingCompleted: (() -> Void)?
    
    var body: some View {
        VStack(spacing: 40) {
            Spacer()
            
            Text("🪥")
                .font(.system(size: 150))
            
            Text("Brush your teeth!")
                .font(.title)
                .fontWeight(.semibold)
            
            Spacer()
            
            Button(action: {
                saveBrushingEvent()
            }) {
                Text("Save")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color.blue)
                    .cornerRadius(12)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .navigationTitle("Brushing Activity")
        .navigationBarTitleDisplayMode(.inline)
    }
    
    private func saveBrushingEvent() {
        let newEvent = BrushingEvent()
        
        // Create updated profile with new event
        var updatedProfile = profile
        updatedProfile.brushingEvents.append(newEvent)
        
        // Update in manager
        profileManager.updateProfile(updatedProfile)
        
        // Notify and dismiss
        onBrushingCompleted?()
        dismiss()
    }
}

#Preview {
    NavigationStack {
        BrushingActivityView(
            profileManager: ProfileManager(),
            profile: Profile(name: "Emma", avatarImageData: nil, brushingEvents: [])
        )
    }
}

