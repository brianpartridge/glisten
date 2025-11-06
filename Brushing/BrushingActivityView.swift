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
    
    @State private var countdown: Int = 3
    
    var onBrushingCompleted: (() -> Void)?
    
    var body: some View {
        VStack(spacing: 40) {
            Spacer()
            
            if countdown > 0 {
                Text("\(countdown)")
                    .font(.system(size: 150, weight: .bold))
                    .foregroundColor(.blue)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Text("🪥")
                    .font(.system(size: 150))
                    .transition(.scale.combined(with: .opacity))
            }
            
            Text(countdown > 0 ? "Get ready..." : "Brush your teeth!")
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
                    .background(countdown > 0 ? Color.gray : Color.blue)
                    .cornerRadius(12)
            }
            .disabled(countdown > 0)
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .navigationTitle("Brushing Activity")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startCountdown()
        }
    }
    
    private func startCountdown() {
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
            withAnimation {
                if countdown > 0 {
                    countdown -= 1
                }
                
                if countdown == 0 {
                    timer.invalidate()
                }
            }
        }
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

