//
//  BrushingActivityViewModel.swift
//  Glisten
//

import SwiftUI
import Photos

@MainActor @Observable
final class BrushingActivityViewModel {
    var state = BrushingActivityView.ViewState()
    var backgroundImage: UIImage?

    private let profileManager: ProfileManager
    private let profile: Profile
    private let photoService: PhotoService
    private var soundManager = SoundManager()
    private let dismiss: () -> Void
    private let onBrushingCompleted: (() -> Void)?

    private var timer: Timer?
    private var milestonesReached: Set<Int> = []
    private var pausedElapsedTime: TimeInterval = 0
    private var selectedPhotoAsset: PHAsset?
    private var backgroundObserver: NSObjectProtocol?

    private let countdownDuration = 3
    #if targetEnvironment(simulator)
    let brushingDuration: TimeInterval = 5
    #else
    let brushingDuration: TimeInterval = 120
    #endif

    var brushingProgress: Double {
        BrushingCalculations.brushingProgress(state: state.brushingState, brushingDuration: brushingDuration)
    }

    init(
        profileManager: ProfileManager,
        profile: Profile,
        photoService: PhotoService,
        dismiss: @escaping () -> Void,
        onBrushingCompleted: (() -> Void)? = nil
    ) {
        self.profileManager = profileManager
        self.profile = profile
        self.photoService = photoService
        self.dismiss = dismiss
        self.onBrushingCompleted = onBrushingCompleted
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.imageRevealStyle = profile.imageRevealStyle
    }

    // MARK: - Actions

    func viewAppeared() {
        soundManager.preloadSounds()
        UIApplication.shared.isIdleTimerDisabled = true
        startCountdown()

        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if case .brushing = self.state.brushingState, !self.state.isPaused {
                self.togglePause()
            }
        }
    }

    func viewDisappeared() {
        stopTimer()
        UIApplication.shared.isIdleTimerDisabled = false
        soundManager.stopBackgroundMusic()

        if let observer = backgroundObserver {
            NotificationCenter.default.removeObserver(observer)
            backgroundObserver = nil
        }
    }

    func pauseButtonTapped() {
        togglePause()
    }

    func completedImageTapped() {
        guard case .completed = state.brushingState else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            state.showingFullImage = true
        }
    }

    func fullImageDismissed() {
        if state.scale == 1.0 {
            withAnimation(.easeInOut(duration: 0.3)) {
                state.showingFullImage = false
            }
        }
    }

    func loadPhoto() async {
        guard let albumId = profile.selectedAlbumIdentifier else { return }
        _ = await photoService.requestAuthorization()

        let recentPhotoIdentifiers = profile.brushingEvents
            .sorted(by: { $0.timestamp < $1.timestamp })
            .compactMap { $0.photoLocalIdentifier }

        guard let asset = photoService.getRandomPhoto(from: albumId, recentlyUsedIdentifiers: recentPhotoIdentifiers) else { return }
        selectedPhotoAsset = asset

        if let image = await photoService.loadImage(
            for: asset,
            targetSize: CGSize(width: 800, height: 800),
            contentMode: .aspectFill
        ) {
            backgroundImage = image
        }
    }

    func handleBrushingStateChange(oldValue: BrushingState, newValue: BrushingState) {
        if case .completed = newValue {
            UIApplication.shared.isIdleTimerDisabled = false
            state.showCompletionOverlay = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.state.showConfetti = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                withAnimation(.easeOut(duration: 0.5)) {
                    self?.state.showCompletionOverlay = false
                }
                if self?.state.isDayComplete == true {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        withAnimation(.easeInOut(duration: 0.5)) {
                            self?.state.showDayCompleteOverlay = true
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                            withAnimation(.easeOut(duration: 0.5)) {
                                self?.state.showDayCompleteOverlay = false
                            }
                            if self?.state.completionStreakMessage != nil {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                    withAnimation(.easeInOut(duration: 0.5)) {
                                        self?.state.showStreakOverlay = true
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                                        withAnimation(.easeOut(duration: 0.5)) {
                                            self?.state.showStreakOverlay = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else if self?.state.completionStreakMessage != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        withAnimation(.easeInOut(duration: 0.5)) {
                            self?.state.showStreakOverlay = true
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                            withAnimation(.easeOut(duration: 0.5)) {
                                self?.state.showStreakOverlay = false
                            }
                        }
                    }
                }
            }
            saveBrushingEvent()
        } else {
            state.showingFullImage = false
            state.showCompletionOverlay = true
            state.scale = 1.0
            state.offset = .zero
            state.lastScale = 1.0
            state.lastOffset = .zero
        }
    }

    func handleFullImageChange(newValue: Bool) {
        if !newValue {
            state.scale = 1.0
            state.offset = .zero
            state.lastScale = 1.0
            state.lastOffset = .zero
        }
    }

    func elapsedTimeFormatted(elapsed: TimeInterval) -> String {
        BrushingCalculations.formatTime(TimeInterval(Int(elapsed)))
    }

    func remainingTimeFormatted(elapsed: TimeInterval) -> String {
        let remainingSeconds = max(0, Int(brushingDuration) - Int(elapsed))
        return BrushingCalculations.formatTime(TimeInterval(remainingSeconds))
    }

    func progressFraction(elapsed: TimeInterval) -> Double {
        min(elapsed / brushingDuration, 1.0)
    }

    // MARK: - Private

    private func startCountdown() {
        state.brushingState = .countdown(remaining: countdownDuration)
        soundManager.playSound(.countdownTick)

        var remaining = countdownDuration
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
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

    private func startBrushing() {
        state.brushingState = .brushing(elapsed: 0)
        milestonesReached = []
        state.isPaused = false
        pausedElapsedTime = 0

        soundManager.playSound(.brushingStart)
        soundManager.startBackgroundMusic()

        let startTime = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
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

    private func togglePause() {
        state.isPaused.toggle()

        if state.isPaused {
            if case .brushing(let elapsed) = state.brushingState {
                pausedElapsedTime = elapsed
            }
            UIApplication.shared.isIdleTimerDisabled = false
            soundManager.pauseBackgroundMusic()
        } else {
            UIApplication.shared.isIdleTimerDisabled = true
            soundManager.resumeBackgroundMusic()
            resumeBrushing()
        }
    }

    private func resumeBrushing() {
        let resumeStartTime = Date()
        let accumulatedTime = pausedElapsedTime

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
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

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func saveBrushingEvent() {
        let photoIdentifier = selectedPhotoAsset?.localIdentifier
        let newEvent = BrushingEvent(photoLocalIdentifier: photoIdentifier)

        var updatedProfile = profile
        updatedProfile.brushingEvents.append(newEvent)
        profileManager.updateProfile(updatedProfile)

        let streak = StreakCalculations.currentStreak(from: updatedProfile.brushingEvents)
        let todayCount = StreakCalculations.todayBrushCount(from: updatedProfile.brushingEvents)
        if todayCount >= StreakCalculations.dailyGoal {
            state.isDayComplete = true
            if streak >= 2 {
                state.completionStreakMessage = "\(streak)-day streak!"
            }
        }

        NotificationScheduler.shared.rescheduleAll(profiles: profileManager.profiles)
        onBrushingCompleted?()
    }
}
