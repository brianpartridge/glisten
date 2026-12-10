//
//  SoundManager.swift
//  Glisten
//

import Foundation

/// The sound boundary of the brushing screen. `RealSoundManager` in the app target conforms.
/// Tests and previews use `FakeSoundManager`.
///
/// Each requirement runs on the main actor and returns at once. A requirement never throws.
/// When a sound cannot play, the conformer plays nothing, and the brush continues.
@MainActor
public protocol SoundManager: AnyObject {
    /// Loads the background music and prepares the audio, so the first sound has no delay.
    /// The brushing screen calls it when the screen appears, before the countdown.
    func preloadSounds()
    /// Plays one short sound effect. It does not stop the background music.
    func playSound(_ sound: SoundEffect)
    /// Starts the background music. The music repeats until a stop.
    func startBackgroundMusic()
    /// Stops the background music. A later start begins at the start of the music.
    func stopBackgroundMusic()
    /// Pauses the background music at its current position. It does nothing when no music plays.
    func pauseBackgroundMusic()
    /// Continues the background music from the position of the last pause.
    func resumeBackgroundMusic()
}

public enum SoundEffect: String, Sendable {
    case countdownTick = "countdown_tick"
    case brushingStart = "brushing_start"
    case quarterComplete = "quarter_complete"
    case halfComplete = "half_complete"
    case threeQuarterComplete = "three_quarter_complete"
    case completed = "completed"
}

/// A `SoundManager` that plays nothing and records each call, for tests and previews.
@MainActor
public final class FakeSoundManager: SoundManager {
    public enum Call: Equatable, Sendable {
        case preloadSounds
        case playSound(SoundEffect)
        case startBackgroundMusic
        case stopBackgroundMusic
        case pauseBackgroundMusic
        case resumeBackgroundMusic
    }

    public private(set) var calls: [Call] = []

    /// The sound effects played, in order.
    public var playedSounds: [SoundEffect] {
        calls.compactMap {
            if case .playSound(let sound) = $0 { return sound }
            return nil
        }
    }

    public init() {}
    public func preloadSounds() { calls.append(.preloadSounds) }
    public func playSound(_ sound: SoundEffect) { calls.append(.playSound(sound)) }
    public func startBackgroundMusic() { calls.append(.startBackgroundMusic) }
    public func stopBackgroundMusic() { calls.append(.stopBackgroundMusic) }
    public func pauseBackgroundMusic() { calls.append(.pauseBackgroundMusic) }
    public func resumeBackgroundMusic() { calls.append(.resumeBackgroundMusic) }
}
