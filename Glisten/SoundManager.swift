//
//  SoundManager.swift
//  Glisten
//
//  Created by Brian Partridge on 11/13/25.
//

import AVFoundation
import SwiftUI

/// Manages sound effects for the brushing activity
class SoundManager {
    private var audioPlayers: [String: AVAudioPlayer] = [:]
    private var backgroundMusicPlayer: AVAudioPlayer?
    
    enum SoundEffect: String {
        case countdownTick = "countdown_tick"
        case brushingStart = "brushing_start"
        case quarterComplete = "quarter_complete"
        case halfComplete = "half_complete"
        case threeQuarterComplete = "three_quarter_complete"
        case completed = "completed"
        
        // System sound IDs for fallback
        var systemSoundID: SystemSoundID {
            switch self {
            case .countdownTick:
                return 1111 // "Swish (Delete)" - Countdown tick
            case .brushingStart:
                return 1150 // Current: "Wheels of time" - Playful start sound
            case .quarterComplete:
                return 1107 // Current: "SMS Received Tone 4" - First milestone
            case .halfComplete:
                return 1107 // Current: "SMS Received Tone 4" - Halfway there
            case .threeQuarterComplete:
                return 1107 // Current: "SMS Received Tone 4" - Almost done
            case .completed:
                return 1008 // Current: "SMS Received Tone 6" - Celebration sound
            }
        }
    }
    
    init() {
        // Configure audio session for playing sounds
        configureAudioSession()
    }
    
    private func configureAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try audioSession.setActive(true)
        } catch {
            print("Failed to configure audio session: \(error)")
        }
    }
    
    /// Play a sound effect
    func playSound(_ effect: SoundEffect) {
        // Try to play custom sound from bundle first
        if let player = loadSoundFile(effect) {
            player.play()
            return
        }
        
        // Fallback to system sound
        AudioServicesPlaySystemSound(effect.systemSoundID)
    }
    
    /// Load a sound file from the app bundle
    private func loadSoundFile(_ effect: SoundEffect) -> AVAudioPlayer? {
        // Check if we already have this player loaded
        if let existingPlayer = audioPlayers[effect.rawValue] {
            existingPlayer.currentTime = 0 // Reset to beginning
            return existingPlayer
        }
        
        // Try to load from bundle (supports mp3, wav, m4a, etc.)
        guard let url = Bundle.main.url(forResource: effect.rawValue, withExtension: "mp3") ??
                        Bundle.main.url(forResource: effect.rawValue, withExtension: "wav") ??
                        Bundle.main.url(forResource: effect.rawValue, withExtension: "m4a") else {
            return nil
        }
        
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            audioPlayers[effect.rawValue] = player
            return player
        } catch {
            print("Failed to load sound file \(effect.rawValue): \(error)")
            return nil
        }
    }
    
    /// Preload all sound files
    func preloadSounds() {
        for effect in [SoundEffect.brushingStart, .quarterComplete, .halfComplete, .threeQuarterComplete, .completed] {
            _ = loadSoundFile(effect)
        }
        
        // Preload background music
        loadBackgroundMusic()
    }
    
    // MARK: - Background Music
    
    /// Load the background music file
    private func loadBackgroundMusic() {
        guard let url = Bundle.main.url(forResource: "Epidemic.Sound.Hygiene.Brushing.Teeth", withExtension: "mp3") else {
            print("Background music file not found")
            return
        }
        
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1 // Loop indefinitely
            player.prepareToPlay()
            backgroundMusicPlayer = player
        } catch {
            print("Failed to load background music: \(error)")
        }
    }
    
    /// Start playing background music
    func startBackgroundMusic() {
        backgroundMusicPlayer?.play()
    }
    
    /// Pause background music
    func pauseBackgroundMusic() {
        backgroundMusicPlayer?.pause()
    }
    
    /// Resume background music (continue from where it was paused)
    func resumeBackgroundMusic() {
        backgroundMusicPlayer?.play()
    }
    
    /// Stop background music and reset to beginning
    func stopBackgroundMusic() {
        backgroundMusicPlayer?.stop()
        backgroundMusicPlayer?.currentTime = 0
    }
    
    /// Check if background music is currently playing
    var isBackgroundMusicPlaying: Bool {
        backgroundMusicPlayer?.isPlaying ?? false
    }
}

