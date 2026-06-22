//
//  BrushingActivityViewModel.swift
//  Glisten
//

import Foundation
import SwiftUI

@MainActor
public protocol SoundManager: AnyObject {
    func preloadSounds()
    func playSound(_ sound: SoundEffect)
    func startBackgroundMusic()
    func stopBackgroundMusic()
    func pauseBackgroundMusic()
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

@MainActor
public final class FakeSoundManager: SoundManager {
    public init() {}
    public func preloadSounds() {}
    public func playSound(_ sound: SoundEffect) {}
    public func startBackgroundMusic() {}
    public func stopBackgroundMusic() {}
    public func pauseBackgroundMusic() {}
    public func resumeBackgroundMusic() {}
}

@MainActor @Observable
public final class BrushingActivityViewModel {
    public struct ViewState: Equatable, Sendable {
        public var brushingState: BrushingState = .none
        public var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        public var imageRevealStyle: ImageRevealStyle = .bubbles
        public var isPaused: Bool = false
        public var showConfetti: Bool = false
        public var showingFullImage: Bool = false
        public var emojiCenter: CGPoint = .zero
        public var scale: CGFloat = 1.0
        public var lastScale: CGFloat = 1.0
        public var offset: CGSize = .zero
        public var lastOffset: CGSize = .zero
        public var isDayComplete: Bool = false
        public var completionStreakMessage: String?

        public enum CompletionOverlay: Equatable, Sendable {
            case greatJob
            case dayComplete
            case streak(String)
        }

        public var completionOverlay: CompletionOverlay?

        public init() {}
    }

    public var state = ViewState()
    public var backgroundImageData: Data?

    private let profileManager: ProfileManager
    private let profile: Profile
    private let photoService: any PhotoService
    private var soundManager: any SoundManager
    private let notificationScheduler: any NotificationScheduler
    private let dismiss: () -> Void
    private let onBrushingCompleted: (() -> Void)?
    private let onSetIdleTimerDisabled: ((Bool) -> Void)?
    private let onObserveBackground: ((@escaping @MainActor () -> Void) -> Any?)?
    private let onRemoveBackgroundObserver: ((Any) -> Void)?
    private var backgroundObserver: Any?

    private var timer: Timer?
    private var milestonesReached: Set<Int> = []
    private var pausedElapsedTime: TimeInterval = 0
    private var selectedPhotoLocalIdentifier: String?

    private let countdownDuration = 3
    public let brushingDuration: TimeInterval

    public var brushingProgress: Double {
        BrushingCalculations.brushingProgress(state: state.brushingState, brushingDuration: brushingDuration)
    }

    public init(
        profileManager: ProfileManager,
        profile: Profile,
        photoService: any PhotoService,
        dismiss: @escaping () -> Void,
        onBrushingCompleted: (() -> Void)? = nil,
        soundManager: (any SoundManager)? = nil,
        onSetIdleTimerDisabled: ((Bool) -> Void)? = nil,
        onObserveBackground: ((@escaping @MainActor () -> Void) -> Any?)? = nil,
        onRemoveBackgroundObserver: ((Any) -> Void)? = nil,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler(),
        brushingDuration: TimeInterval? = nil
    ) {
        self.profileManager = profileManager
        self.profile = profile
        self.photoService = photoService
        self.dismiss = dismiss
        self.onBrushingCompleted = onBrushingCompleted
        self.soundManager = soundManager ?? FakeSoundManager()
        self.notificationScheduler = notificationScheduler
        #if targetEnvironment(simulator)
        self.brushingDuration = brushingDuration ?? 5
        #else
        self.brushingDuration = brushingDuration ?? 120
        #endif
        self.onSetIdleTimerDisabled = onSetIdleTimerDisabled
        self.onObserveBackground = onObserveBackground
        self.onRemoveBackgroundObserver = onRemoveBackgroundObserver
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.imageRevealStyle = profile.imageRevealStyle
    }

    // MARK: - Actions

    public func viewAppeared() {
        soundManager.preloadSounds()
        onSetIdleTimerDisabled?(true)
        startCountdown()

        backgroundObserver = onObserveBackground? { [weak self] in
            guard let self else { return }
            if case .brushing = self.state.brushingState, !self.state.isPaused {
                self.togglePause()
            }
        }
    }

    public func viewDisappeared() {
        stopTimer()
        onSetIdleTimerDisabled?(false)
        soundManager.stopBackgroundMusic()

        if let observer = backgroundObserver {
            onRemoveBackgroundObserver?(observer)
            backgroundObserver = nil
        }
    }

    public func pauseButtonTapped() {
        togglePause()
    }

    public func completedImageTapped() {
        guard case .completed = state.brushingState else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            state.showingFullImage = true
        }
    }

    public func fullImageDismissed() {
        if state.scale == 1.0 {
            withAnimation(.easeInOut(duration: 0.3)) {
                state.showingFullImage = false
            }
        }
    }

    public func loadPhoto() async {
        guard let albumId = profile.selectedAlbumIdentifier else { return }
        _ = await photoService.requestAuthorization()

        let profileEvents = profileManager.events(for: profile.id)
        let recentPhotoIdentifiers = profileEvents
            .sorted(by: { $0.timestamp < $1.timestamp })
            .compactMap { $0.photoLocalIdentifier }
        let viewedPhotoIdentifiers = Set(profileEvents.compactMap { $0.photoLocalIdentifier })

        guard let localIdentifier = photoService.getRandomPhotoIdentifier(
            from: albumId,
            viewedIdentifiers: Array(viewedPhotoIdentifiers),
            recentlyUsedIdentifiers: recentPhotoIdentifiers
        ) else { return }

        selectedPhotoLocalIdentifier = localIdentifier

        if let data = await photoService.loadImageData(for: localIdentifier, targetWidth: 800, targetHeight: 800) {
            backgroundImageData = data
        }
    }

    public func handleBrushingStateChange(oldValue: BrushingState, newValue: BrushingState) {
        if case .completed = newValue {
            onSetIdleTimerDisabled?(false)
            state.completionOverlay = .greatJob
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.state.showConfetti = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                withAnimation(.easeOut(duration: 0.5)) {
                    self?.state.completionOverlay = nil
                }
                self?.scheduleCompletionOverlays()
            }
            saveBrushingEvent()
        } else {
            state.showingFullImage = false
            state.completionOverlay = nil
            state.scale = 1.0
            state.offset = .zero
            state.lastScale = 1.0
            state.lastOffset = .zero
        }
    }

    public func handleFullImageChange(newValue: Bool) {
        if !newValue {
            state.scale = 1.0
            state.offset = .zero
            state.lastScale = 1.0
            state.lastOffset = .zero
        }
    }

    public func elapsedTimeFormatted(elapsed: TimeInterval) -> String {
        BrushingCalculations.formatTime(TimeInterval(Int(elapsed)))
    }

    public func remainingTimeFormatted(elapsed: TimeInterval) -> String {
        let remainingSeconds = max(0, Int(brushingDuration) - Int(elapsed))
        return BrushingCalculations.formatTime(TimeInterval(remainingSeconds))
    }

    public func progressFraction(elapsed: TimeInterval) -> Double {
        min(elapsed / brushingDuration, 1.0)
    }

    // MARK: - Private

    private func startCountdown() {
        state.brushingState = .countdown(remaining: countdownDuration)
        soundManager.playSound(.countdownTick)

        var remaining = countdownDuration
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                withAnimation {
                    remaining -= 1
                    if remaining > 0 {
                        self.state.brushingState = .countdown(remaining: remaining)
                        self.soundManager.playSound(.countdownTick)
                    } else {
                        self.stopTimer()
                        self.startBrushing()
                    }
                }
            }
        }
    }

    private func startBrushing() {
        state.brushingState = .brushing(elapsed: 0)
        milestonesReached = []
        state.isPaused = false
        pausedElapsedTime = 0

        soundManager.playSound(.brushingStart)
        soundManager.startBackgroundMusic()

        let startTime = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.state.isPaused else { return }

                let elapsed = self.pausedElapsedTime + Date().timeIntervalSince(startTime)

                if elapsed >= self.brushingDuration {
                    withAnimation {
                        self.stopTimer()
                        self.state.brushingState = .completed
                    }
                    self.soundManager.stopBackgroundMusic()
                    self.soundManager.playSound(.completed)
                } else {
                    self.state.brushingState = .brushing(elapsed: elapsed)
                    self.checkMilestones(elapsed: elapsed)
                }
            }
        }
    }

    private func togglePause() {
        state.isPaused.toggle()

        if state.isPaused {
            if case .brushing(let elapsed) = state.brushingState {
                pausedElapsedTime = elapsed
            }
            onSetIdleTimerDisabled?(false)
            soundManager.pauseBackgroundMusic()
        } else {
            onSetIdleTimerDisabled?(true)
            soundManager.resumeBackgroundMusic()
            resumeBrushing()
        }
    }

    private func resumeBrushing() {
        let resumeStartTime = Date()
        let accumulatedTime = pausedElapsedTime

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.state.isPaused else { return }

                let elapsed = accumulatedTime + Date().timeIntervalSince(resumeStartTime)

                if elapsed >= self.brushingDuration {
                    withAnimation {
                        self.stopTimer()
                        self.state.brushingState = .completed
                    }
                    self.soundManager.stopBackgroundMusic()
                    self.soundManager.playSound(.completed)
                } else {
                    self.state.brushingState = .brushing(elapsed: elapsed)
                    self.checkMilestones(elapsed: elapsed)
                }
            }
        }
    }

    private func checkMilestones(elapsed: TimeInterval) {
        let new = BrushingCalculations.newMilestones(elapsed: elapsed, brushingDuration: brushingDuration, alreadyReached: milestonesReached)
        for milestone in new.sorted() {
            milestonesReached.insert(milestone)
            switch milestone {
            case 25: soundManager.playSound(.quarterComplete)
            case 50: soundManager.playSound(.halfComplete)
            case 75: soundManager.playSound(.threeQuarterComplete)
            default: break
            }
        }
    }

    private func scheduleCompletionOverlays() {
        var overlays: [ViewState.CompletionOverlay] = []
        if state.isDayComplete {
            overlays.append(.dayComplete)
        }
        if let streakMessage = state.completionStreakMessage {
            overlays.append(.streak(streakMessage))
        }
        showOverlaySequence(overlays, index: 0)
    }

    private func showOverlaySequence(_ overlays: [ViewState.CompletionOverlay], index: Int) {
        guard index < overlays.count else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            withAnimation(.easeInOut(duration: 0.5)) {
                self?.state.completionOverlay = overlays[index]
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                withAnimation(.easeOut(duration: 0.5)) {
                    self?.state.completionOverlay = nil
                }
                self?.showOverlaySequence(overlays, index: index + 1)
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func saveBrushingEvent() {
        let newEvent = BrushingEvent(
            profileID: profile.id,
            photoLocalIdentifier: selectedPhotoLocalIdentifier
        )
        profileManager.addEvent(newEvent)

        let allEvents = profileManager.events(for: profile.id)
        let tokenEntries = TokenCalculations.entries(profileID: profile.id, allEventsAfterSave: allEvents)
        profileManager.addLedgerEntries(tokenEntries)
        let streak = StreakCalculations.currentStreak(from: allEvents)
        let todayCount = StreakCalculations.todayBrushCount(from: allEvents)
        if todayCount >= StreakCalculations.dailyGoal {
            state.isDayComplete = true
            if streak >= 2 {
                state.completionStreakMessage = "\(streak)-day streak!"
            }
        }

        notificationScheduler.rescheduleAll(profiles: profileManager.profiles, events: profileManager.allEvents())
        onBrushingCompleted?()
    }
}
