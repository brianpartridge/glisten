//
//  BrushingActivityViewModel.swift
//  Glisten
//

import Clocks
import Dependencies
import Foundation
import SQLiteData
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

/// The app services that each `BrushingActivityViewModel` gets. The app target supplies the
/// real sound manager and UIKit closures. The defaults are fakes for tests and previews.
@MainActor
public struct BrushingActivityServices {
    public var makeSoundManager: @MainActor () -> any SoundManager
    public var onSetIdleTimerDisabled: ((Bool) -> Void)?
    public var onObserveBackground: ((@escaping @MainActor () -> Void) -> Any?)?
    public var onRemoveBackgroundObserver: ((Any) -> Void)?
    public var brushingDuration: @MainActor () -> TimeInterval?
    public var brushingControlStyle: @MainActor () -> BrushingControlStyle

    public init(
        makeSoundManager: @MainActor @escaping () -> any SoundManager = { FakeSoundManager() },
        onSetIdleTimerDisabled: ((Bool) -> Void)? = nil,
        onObserveBackground: ((@escaping @MainActor () -> Void) -> Any?)? = nil,
        onRemoveBackgroundObserver: ((Any) -> Void)? = nil,
        brushingDuration: @MainActor @escaping () -> TimeInterval? = { nil },
        brushingControlStyle: @MainActor @escaping () -> BrushingControlStyle = { .legacy }
    ) {
        self.makeSoundManager = makeSoundManager
        self.onSetIdleTimerDisabled = onSetIdleTimerDisabled
        self.onObserveBackground = onObserveBackground
        self.onRemoveBackgroundObserver = onRemoveBackgroundObserver
        self.brushingDuration = brushingDuration
        self.brushingControlStyle = brushingControlStyle
    }
}

@MainActor @Observable
public final class BrushingActivityViewModel {
    public struct ViewState: Equatable, Sendable {
        public enum CompletionTone: Equatable, Sendable {
            case token
            case dayComplete
            case streak
        }

        public struct CompletionSummaryItem: Equatable, Sendable, Identifiable {
            public let id: String
            public let text: String
            public let systemImage: String
            public let tone: CompletionTone

            public init(id: String, text: String, systemImage: String, tone: CompletionTone) {
                self.id = id
                self.text = text
                self.systemImage = systemImage
                self.tone = tone
            }
        }

        public enum ImagePresentation: Equatable, Sendable {
            /// The reveal effect (tile grid, blur, etc.) is animating during countdown and brushing.
            case scaledFullScreenGrid
            /// The reveal is complete; a single Image is on screen alongside the completion overlay.
            case scaledFullScreenImage
            /// User tapped the revealed image; a zoomable fullscreen viewer is shown.
            case zoomedFullImage
        }

        /// Whether the brush has a photo to reveal.
        public enum PhotoStatus: Equatable, Sendable {
            /// The profile has an album, and the photo is not loaded yet.
            case loading
            /// The photo is loaded.
            case loaded
            /// The profile has no album, the album has no photo, or the photo failed to load.
            case unavailable
        }

        public var brushingState: BrushingState = .none
        public var photoStatus: PhotoStatus = .loading
        public var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        public var imageRevealStyle: ImageRevealStyle = .bubbles
        public var isPaused: Bool = false
        public var showConfetti: Bool = false
        public var imagePresentation: ImagePresentation = .scaledFullScreenGrid
        public var emojiCenter: CGPoint = .zero
        public var scale: CGFloat = 1.0
        public var lastScale: CGFloat = 1.0
        public var offset: CGSize = .zero
        public var lastOffset: CGSize = .zero
        public var isDayComplete: Bool = false
        public var completionStreakMessage: String?
        public var tokensEarnedThisSession: Int = 0
        public var completionSummaryItems: [CompletionSummaryItem] = []
        /// True when the brush did not save. The completion card then says so, and shows no
        /// token, day, or streak line and no confetti.
        public var saveFailed: Bool = false
        /// The elapsed-time model of the brush. A view can compute progress for each frame
        /// with `timeline.progress(at:)`.
        public var timeline = BrushingTimeline(duration: 0)
        /// A random value that is constant for one brush session. Reveal effects use it to
        /// build repeatable layouts.
        public var seed: UInt64 = 0
        /// The playback controls for this brush. The style is read when the brush starts.
        public var controlStyle: BrushingControlStyle = .legacy
        /// The corner where the floating control rests during the brush. Each brush starts at
        /// the bottom trailing corner.
        public var floatingControlCorner: FloatingControlCorner = .bottomTrailing
        /// Whether the floating control shows. It fades out at completion.
        public var isFloatingControlVisible: Bool = true

        public init() {}
    }

    public var state = ViewState()
    public var backgroundImageData: Data?
    public let muteWarningViewModel: MuteWarningViewModel
    public let deviceMuteMonitor: DeviceMuteMonitor

    private let profileManager: ProfileManager
    private let profile: Profile
    private let photoService: any PhotoService
    private var soundManager: any SoundManager
    let notificationScheduler: any NotificationScheduler
    private let dismiss: () -> Void
    private let onBrushingCompleted: (() -> Void)?
    private let onSetIdleTimerDisabled: ((Bool) -> Void)?
    private let onObserveBackground: ((@escaping @MainActor () -> Void) -> Any?)?
    private let onRemoveBackgroundObserver: ((Any) -> Void)?
    private var backgroundObserver: Any?

    @ObservationIgnored @Dependency(\.continuousClock) private var clock
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.withRandomNumberGenerator) private var withRandomNumberGenerator
    @ObservationIgnored @Dependency(\.glistenLog) private var log
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database

    private var timerTask: Task<Void, Never>?
    private var milestonesReached: Set<Int> = []
    private var selectedPhotoLocalIdentifier: String?
    /// The cloud identifier of the selected photo, or `nil` when the mapping failed (issue #96).
    private var selectedPhotoCloudIdentifier: String?
    private var handledBrushingState: BrushingState = .none

    private let countdownDuration = 3
    private static let countdownInterval: Duration = .seconds(1)
    private static let brushingTickInterval: Duration = .milliseconds(100)
    public let brushingDuration: TimeInterval

    /// The brush duration when the caller gives none: 5 seconds in the simulator, 2 minutes on a device.
    public static var defaultBrushingDuration: TimeInterval {
        #if targetEnvironment(simulator)
        5
        #else
        120
        #endif
    }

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
        deviceMuteMonitor: DeviceMuteMonitor = DeviceMuteMonitor(),
        brushingDuration: TimeInterval? = nil,
        controlStyle: BrushingControlStyle = .legacy
    ) {
        self.profileManager = profileManager
        self.profile = profile
        self.photoService = photoService
        self.dismiss = dismiss
        self.onBrushingCompleted = onBrushingCompleted
        self.soundManager = soundManager ?? FakeSoundManager()
        self.notificationScheduler = notificationScheduler
        self.deviceMuteMonitor = deviceMuteMonitor
        self.muteWarningViewModel = MuteWarningViewModel(deviceMuteMonitor: deviceMuteMonitor)
        self.brushingDuration = brushingDuration ?? Self.defaultBrushingDuration
        self.onSetIdleTimerDisabled = onSetIdleTimerDisabled
        self.onObserveBackground = onObserveBackground
        self.onRemoveBackgroundObserver = onRemoveBackgroundObserver
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.imageRevealStyle = profile.imageRevealStyle
        state.photoStatus = profile.selectedAlbumIdentifier == nil ? .unavailable : .loading
        state.timeline = BrushingTimeline(duration: self.brushingDuration)
        state.controlStyle = controlStyle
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

    /// The user dragged the floating control and released it. It rests in `corner`.
    public func floatingControlSnapped(to corner: FloatingControlCorner) {
        state.floatingControlCorner = corner
    }

    public func completedImageTapped() {
        guard state.imagePresentation == .scaledFullScreenImage else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            state.imagePresentation = .zoomedFullImage
        }
    }

    public func fullImageDismissed() {
        guard state.imagePresentation == .zoomedFullImage else { return }
        guard state.scale == 1.0 else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            state.imagePresentation = .scaledFullScreenImage
        }
    }

    public func loadPhoto() async {
        let data = await loadPhotoData()
        backgroundImageData = data
        state.photoStatus = data == nil ? .unavailable : .loaded
        // The cloud mapping runs after the photo shows, so it cannot delay the reveal.
        if let localIdentifier = selectedPhotoLocalIdentifier {
            selectedPhotoCloudIdentifier = await photoService
                .cloudIdentifiers(forLocalIdentifiers: [localIdentifier])[localIdentifier]?.identifier
        }
    }

    /// Picks a photo with `BrushPhotoPicker`, and loads it. The cloud identifier of the picked
    /// photo goes into the event, so other devices can find the photo (issue #96).
    private func loadPhotoData() async -> Data? {
        let profileID = profile.id
        let (profileEvents, selections) = await log.withErrorLogging(
            .database,
            "The event and album entry read failed. Returns no events and no album entries."
        ) {
            try await database.read { db in
                (
                    try BrushingEvent.forProfile(profileID).fetchAll(db),
                    try ProfileAlbumSelection.forProfile(profileID).fetchAll(db)
                )
            }
        } ?? ([], [])
        // A restore can keep the album entries and clear the album column, so either one
        // names an album.
        guard profile.selectedAlbumIdentifier != nil || !selections.isEmpty else { return nil }
        _ = await photoService.requestAuthorization()
        guard let localIdentifier = await BrushPhotoPicker.pick(
            albumColumn: profile.selectedAlbumIdentifier,
            selections: selections,
            events: profileEvents,
            photoService: photoService
        ) else { return nil }
        // `loadPhoto()` maps the cloud identifier later. A brush that ends before that saves
        // its photo with no cloud identifier.
        selectedPhotoLocalIdentifier = localIdentifier

        return await photoService.loadImageData(for: localIdentifier, targetWidth: 800, targetHeight: 800)
    }

    /// Runs the side effects of a change of `state.brushingState`.
    ///
    /// The view model calls this itself each time it changes the brushing state. A view can
    /// still forward `onChange(of: state.brushingState)` here: a call for a state that is
    /// already handled as `.completed` does nothing, so a brush is never saved two times.
    public func handleBrushingStateChange(oldValue: BrushingState, newValue: BrushingState) {
        if newValue == .completed, handledBrushingState == .completed { return }
        handledBrushingState = newValue
        if case .completed = newValue {
            onSetIdleTimerDisabled?(false)
            saveBrushingEvent()
            // Every reveal style is fully visible with all motion complete at progress 1.
            imageRevealed()
            if state.controlStyle == .floating {
                state.isFloatingControlVisible = false
            }
        } else {
            state.isFloatingControlVisible = true
            state.imagePresentation = .scaledFullScreenGrid
            state.showConfetti = false
            state.scale = 1.0
            state.offset = .zero
            state.lastScale = 1.0
            state.lastOffset = .zero
        }
    }

    /// Shows the full image after the reveal. Brushing completion calls it for every style.
    private func imageRevealed() {
        guard state.imagePresentation == .scaledFullScreenGrid else { return }
        withAnimation(.easeInOut(duration: 0.4)) {
            state.imagePresentation = .scaledFullScreenImage
        }
    }

    /// Called from the completion card's icon-frame GeometryReader once it has appeared.
    /// Captures the center and fires confetti in one step so the particles start from a
    /// real position (no arbitrary delay needed to wait for layout).
    ///
    /// With the floating control, the confetti comes from the control, so this does nothing.
    public func completionCardCentered(at center: CGPoint) {
        guard state.controlStyle == .legacy else { return }
        confettiOriginChanged(to: center)
    }

    /// Fires the confetti from `center`. The floating control calls this with its own center
    /// when the brush is complete.
    /// When the save failed, there is no confetti.
    public func confettiOriginChanged(to center: CGPoint) {
        guard !state.saveFailed else { return }
        state.emojiCenter = center
        state.showConfetti = true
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

    /// Saves the event and its tokens in one transaction. The completion card shows the
    /// tokens, the day, and the streak only from the rows that the save wrote. When the save
    /// fails, the card says that the brush was not saved, and the milestone check does not run.
    private func saveBrushingEvent() {
        let date = now
        let newEvent = BrushingEvent(
            profileID: profile.id,
            timestamp: date,
            photoLocalIdentifier: selectedPhotoLocalIdentifier,
            photoCloudIdentifier: selectedPhotoCloudIdentifier
        )
        let save: BrushSave
        do {
            let calendar = calendar
            save = try database.write { db in
                try BrushSave.write(newEvent, now: date, calendar: calendar, in: db)
            }
        } catch {
            log.error(.database, "The brush save failed. The brush was not saved.", error: error)
            state.saveFailed = true
            state.tokensEarnedThisSession = 0
            state.isDayComplete = false
            state.completionStreakMessage = nil
            state.completionSummaryItems = []
            return
        }

        let allEvents = save.allEvents
        state.tokensEarnedThisSession = save.ledgerEntries.reduce(0) { $0 + $1.amount }
        let streak = StreakCalculations.currentStreak(from: allEvents, referenceDate: date, calendar: calendar)
        let todayCount = StreakCalculations.todayBrushCount(from: allEvents, referenceDate: date, calendar: calendar)
        if todayCount >= StreakCalculations.dailyGoal {
            state.isDayComplete = true
            if streak >= 2 {
                state.completionStreakMessage = "\(streak)-day streak!"
            }
        }
        state.completionSummaryItems = ViewState.CompletionSummaryItem.items(
            tokensEarned: state.tokensEarnedThisSession,
            isDayComplete: state.isDayComplete,
            streakMessage: state.completionStreakMessage
        )

        notificationScheduler.rescheduleAll(profiles: profileManager.profiles)
        onBrushingCompleted?()
    }
}

// MARK: - Timer

extension BrushingActivityViewModel {
    private func setBrushingState(_ newValue: BrushingState) {
        let oldValue = state.brushingState
        state.brushingState = newValue
        handleBrushingStateChange(oldValue: oldValue, newValue: newValue)
    }

    private func startCountdown() {
        stopTimer()
        state.seed = withRandomNumberGenerator { UInt64.random(in: .min ... .max, using: &$0) }
        state.timeline = BrushingTimeline(duration: brushingDuration)
        setBrushingState(.countdown(remaining: countdownDuration))
        soundManager.playSound(.countdownTick)

        timerTask = Task { [weak self, clock] in
            for await _ in clock.timer(interval: Self.countdownInterval) {
                guard let self, !Task.isCancelled else { return }
                if self.countdownTicked() { return }
            }
        }
    }

    /// Moves the countdown one step. Returns `true` when the countdown is over.
    private func countdownTicked() -> Bool {
        guard case .countdown(let remaining) = state.brushingState else { return true }
        let next = remaining - 1
        if next > 0 {
            withAnimation {
                setBrushingState(.countdown(remaining: next))
            }
            soundManager.playSound(.countdownTick)
            return false
        }
        withAnimation {
            startBrushing()
        }
        return true
    }

    private func startBrushing() {
        stopTimer()
        milestonesReached = []
        state.isPaused = false
        state.timeline.start(at: now)
        setBrushingState(.brushing(elapsed: 0))

        soundManager.playSound(.brushingStart)
        soundManager.startBackgroundMusic()

        startBrushingTimer()
    }

    private func startBrushingTimer() {
        stopTimer()
        timerTask = Task { [weak self, clock] in
            for await _ in clock.timer(interval: Self.brushingTickInterval) {
                guard let self, !Task.isCancelled else { return }
                if self.brushingTicked() { return }
            }
        }
    }

    /// Publishes the elapsed time and plays cues. Returns `true` when the brush is complete.
    private func brushingTicked() -> Bool {
        guard case .brushing = state.brushingState, !state.timeline.isPaused else { return true }
        let date = now
        let elapsed = state.timeline.elapsed(at: date)

        if state.timeline.isComplete(at: date) {
            completeBrushing()
            return true
        }
        setBrushingState(.brushing(elapsed: elapsed))
        checkMilestones(elapsed: elapsed)
        return false
    }

    private func completeBrushing() {
        stopTimer()
        withAnimation {
            setBrushingState(.completed)
        }
        soundManager.stopBackgroundMusic()
        soundManager.playSound(.completed)
    }

    private func togglePause() {
        guard case .brushing = state.brushingState else { return }
        let date = now

        // The duration can end between two timer ticks. Complete the brush instead of
        // freezing it at the full duration, so the event is saved.
        if !state.isPaused, state.timeline.isComplete(at: date) {
            completeBrushing()
            return
        }

        if state.isPaused {
            state.isPaused = false
            state.timeline.resume(at: date)
            onSetIdleTimerDisabled?(true)
            soundManager.resumeBackgroundMusic()
            startBrushingTimer()
        } else {
            state.isPaused = true
            state.timeline.pause(at: date)
            stopTimer()
            setBrushingState(.brushing(elapsed: state.timeline.elapsed(at: date)))
            onSetIdleTimerDisabled?(false)
            soundManager.pauseBackgroundMusic()
        }
    }

    private func checkMilestones(elapsed: TimeInterval) {
        let new = BrushingCalculations.newMilestones(
            elapsed: elapsed,
            brushingDuration: brushingDuration,
            alreadyReached: milestonesReached
        )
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
        timerTask?.cancel()
        timerTask = nil
    }
}
