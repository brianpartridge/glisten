//
//  BrushingActivityView.swift
//  Brushing
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

// MARK: - Brushing State

enum BrushingState {
    case none
    case countdown(remaining: Int)
    case brushing(elapsed: TimeInterval)
    case completed
}

struct BrushingActivityView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var profileManager: ProfileManager
    let profile: Profile
    
    @State private var state: BrushingState = .none
    @State private var timer: Timer?
    
    private let countdownDuration = 3
    private let brushingDuration: TimeInterval = 120 // 2 minutes
    
    var onBrushingCompleted: (() -> Void)?
    
    var body: some View {
        VStack(spacing: 40) {
            Spacer()
            
            // Main content area
            switch state {
            case .none:
                EmptyView()
                
            case .countdown(let remaining):
                Text("\(remaining)")
                    .font(.system(size: 150, weight: .bold))
                    .foregroundColor(.blue)
                    .transition(.scale.combined(with: .opacity))
                
                Text("Get ready...")
                    .font(.title)
                    .fontWeight(.semibold)
                
            case .brushing(_):
                Text("🪥")
                    .font(.system(size: 150))
                    .transition(.scale.combined(with: .opacity))
                
                Text("Brush your teeth!")
                    .font(.title)
                    .fontWeight(.semibold)
                
            case .completed:
                Text("🎉")
                    .font(.system(size: 150))
                    .transition(.scale.combined(with: .opacity))
                
                Text("Great job!")
                    .font(.title)
                    .fontWeight(.semibold)
            }
            
            Spacer()
            
            // Bottom area - timer info or save button
            VStack(spacing: 16) {
                switch state {
                case .brushing(let elapsed):
                    brushingTimerView(elapsed: elapsed)
                    
                case .completed:
                    saveButton
                    
                default:
                    // Empty space during countdown and none states
                    Color.clear.frame(height: 100)
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .navigationTitle("Brushing Activity")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startCountdown()
        }
        .onDisappear {
            stopTimer()
        }
    }
    
    // MARK: - Views
    
    private var saveButton: some View {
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
    }
    
    private func brushingTimerView(elapsed: TimeInterval) -> some View {
        VStack(spacing: 12) {
            // Progress bar
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    // Background
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.2))
                        .frame(height: 12)
                    
                    // Progress
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.blue)
                        .frame(width: geometry.size.width * min(elapsed / brushingDuration, 1.0), height: 12)
                }
            }
            .frame(height: 12)
            
            // Time labels
            HStack {
                // Elapsed time
                VStack(alignment: .leading, spacing: 4) {
                    Text("Elapsed")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(formatTime(elapsed))
                        .font(.title3)
                        .fontWeight(.semibold)
                }
                
                Spacer()
                
                // Remaining time
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Remaining")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(formatTime(max(0, brushingDuration - elapsed)))
                        .font(.title3)
                        .fontWeight(.semibold)
                }
            }
        }
    }
    
    // MARK: - Timer Logic
    
    private func startCountdown() {
        state = .countdown(remaining: countdownDuration)
        
        var remaining = countdownDuration
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            withAnimation {
                remaining -= 1
                
                if remaining > 0 {
                    state = .countdown(remaining: remaining)
                } else {
                    stopTimer()
                    startBrushing()
                }
            }
        }
    }
    
    private func startBrushing() {
        state = .brushing(elapsed: 0)
        
        let startTime = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            let elapsed = Date().timeIntervalSince(startTime)
            
            if elapsed >= brushingDuration {
                withAnimation {
                    stopTimer()
                    state = .completed
                }
            } else {
                state = .brushing(elapsed: elapsed)
            }
        }
    }
    
    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
    
    private func formatTime(_ timeInterval: TimeInterval) -> String {
        let minutes = Int(timeInterval) / 60
        let seconds = Int(timeInterval) % 60
        return String(format: "%d:%02d", minutes, seconds)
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

