//
//  SoundManager.swift
//  Glisten
//
//  Created by Brian Partridge on 11/13/25.
//

import AVFoundation
import AudioToolbox
import GlistenCore

/// Manages sound effects for the brushing activity.
///
/// Sound effects use system sounds only. The app bundle has no sound effect files.
/// Background music is a bundled file and plays through `AVAudioPlayer`.
@MainActor
class RealSoundManager: SoundManager {
    private var backgroundMusicPlayer: AVAudioPlayer?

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

    /// The system sound for each effect. Each effect has a different sound.
    ///
    /// Apple does not publish a list of system sound IDs. These IDs come from the community list of
    /// the files in `/System/Library/Audio/UISounds` (for example the iPhoneDevWiki "AudioServices"
    /// page). Each ID is a short UI sound or a short alert tone. Nobody has listened to this set on
    /// a device yet. Check each cue on a device and replace an ID that is silent or unsuitable.
    private func systemSoundID(for effect: SoundEffect) -> SystemSoundID {
        switch effect {
        case .countdownTick:
            return 1057 // Tink: a short click for each countdown second
        case .brushingStart:
            return 1113 // begin_record: a short start tone
        case .quarterComplete:
            return 1021 // Bloom
        case .halfComplete:
            return 1022 // Calypso
        case .threeQuarterComplete:
            return 1034 // Tiptoes
        case .completed:
            return 1025 // Fanfare
        }
    }

    /// Play a sound effect
    func playSound(_ effect: SoundEffect) {
        AudioServicesPlaySystemSound(systemSoundID(for: effect))
    }

    /// Preload the background music. System sounds need no preload.
    func preloadSounds() {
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
