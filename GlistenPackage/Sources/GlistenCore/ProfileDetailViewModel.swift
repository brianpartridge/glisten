//
//  ProfileDetailViewModel.swift
//  Glisten
//

import Dependencies
import Foundation
import SwiftUI

@MainActor @Observable
public final class ProfileDetailViewModel {
    public struct Constants {
        public static let recentBrushingEventsLimit: Int = 3
    }

    public struct ViewState: Equatable, Sendable {
        public enum MessageTone: Equatable, Sendable {
            case accent
            case success
            case warning
        }

        public struct StatusMessageModel: Equatable, Sendable, Identifiable {
            /// What a tap on the message does.
            public enum Action: Equatable, Sendable {
                /// Opens the parental gate, then the edit screen, to choose the album again.
                case chooseAlbum
            }

            public let id: String
            public let text: String
            public let systemImage: String
            public let tone: MessageTone
            /// Nil when the message cannot be tapped.
            public let action: Action?

            public init(id: String, text: String, systemImage: String, tone: MessageTone, action: Action? = nil) {
                self.id = id
                self.text = text
                self.systemImage = systemImage
                self.tone = tone
                self.action = action
            }
        }

        public struct TodayPromptModel: Equatable, Sendable {
            public let title: String
            public let subtitle: String?
            public let systemImage: String
            public let tone: MessageTone
            public let buttonTitle: String

            public init(title: String, subtitle: String?, systemImage: String, tone: MessageTone, buttonTitle: String) {
                self.title = title
                self.subtitle = subtitle
                self.systemImage = systemImage
                self.tone = tone
                self.buttonTitle = buttonTitle
            }
        }

        public struct StreakKeeperPromptModel: Equatable, Sendable {
            public let title: String
            public let subtitle: String
            public let buttonTitle: String
            public let canAfford: Bool

            public init(title: String, subtitle: String, buttonTitle: String, canAfford: Bool) {
                self.title = title
                self.subtitle = subtitle
                self.buttonTitle = buttonTitle
                self.canAfford = canAfford
            }
        }

        public var profileName: String = ""
        public var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        public var avatarImageData: Data?
        public var brushingEventCount: Int = 0
        public var isBirthday: Bool = false
        public var showConfetti: Bool = false
        public var hasShownBirthdayConfetti: Bool = false
        public var shouldLoadThumbnails: Bool = false
        public var navigateToBrushingActivity: Bool = false
        public enum ActiveSheet: Equatable, Sendable, Identifiable {
            case parentalGate
            case editProfile
            case rewardsShop

            public var id: Self { self }
        }

        public var activeSheet: ActiveSheet?
        public var fullscreenPhotoIdentifier: String?
        public var profileWasDeleted: Bool = false
        public var todayBrushCount: Int = 0
        public var currentStreak: Int = 0
        public var tokenBalance: Int = 0
        public var showsTokenBalance: Bool = false
        public var showsViewAllActivity: Bool = false
        public var statusMessages: [StatusMessageModel] = []
        public var todayPrompt: TodayPromptModel?
        public var streakKeeperPrompt: StreakKeeperPromptModel?
        public var streakMilestoneMessage: String?
        public var showStreakMilestone: Bool = false

        public init() {}
    }

    public var state = ViewState()
    public var editProfileViewModel: ProfileCreationViewModel?
    public var rewardsShopViewModel: RewardsShopViewModel?
    public let muteWarningViewModel: MuteWarningViewModel
    /// The brushing screen's view model. It exists from the start of a brush until the screen goes away.
    public var brushingActivityViewModel: BrushingActivityViewModel?
    public var todayBrushingEvents: [BrushingEvent] = []
    public var previousBrushingEvents: [BrushingEvent] = []

    public let profileManager: ProfileManager
    public let photoService: any PhotoService
    private let profileId: UUID
    private let onProfileDeleted: (() -> Void)?
    private let onUpdateTipParameters: ((Int, Bool) -> Void)?
    /// Shared with every screen. Pass it to the brushing screen's view model.
    public let deviceMuteMonitor: DeviceMuteMonitor
    private let albumTitleProvider: ((String) -> String?)?
    private let notificationScheduler: any NotificationScheduler
    private let brushingActivityServices: BrushingActivityServices
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.refreshSignal) fileprivate var refreshSignal
    /// Listens for day and app state changes. It holds the view model weakly and ends at deinit.
    @ObservationIgnored nonisolated(unsafe) fileprivate var refreshTask: Task<Void, Never>?
    /// Listens for database changes, also changes from iCloud sync. It holds the view model
    /// weakly and ends at deinit.
    @ObservationIgnored nonisolated(unsafe) fileprivate var changesTask: Task<Void, Never>?
    /// The Streak Keeper opportunity at the last refresh. A purchase repairs this gap.
    @ObservationIgnored private var streakKeeperOpportunity: StreakKeeperCalculations.Opportunity?

    public init(
        profileManager: ProfileManager,
        profileId: UUID,
        photoService: any PhotoService,
        onProfileDeleted: (() -> Void)? = nil,
        onUpdateTipParameters: ((Int, Bool) -> Void)? = nil,
        deviceMuteMonitor: DeviceMuteMonitor = DeviceMuteMonitor(),
        albumTitleProvider: ((String) -> String?)? = nil,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler(),
        brushingActivityServices: BrushingActivityServices = BrushingActivityServices()
    ) {
        self.profileManager = profileManager
        self.profileId = profileId
        self.photoService = photoService
        self.onProfileDeleted = onProfileDeleted
        self.onUpdateTipParameters = onUpdateTipParameters
        self.deviceMuteMonitor = deviceMuteMonitor
        self.muteWarningViewModel = MuteWarningViewModel(deviceMuteMonitor: deviceMuteMonitor)
        self.albumTitleProvider = albumTitleProvider
        self.notificationScheduler = notificationScheduler
        self.brushingActivityServices = brushingActivityServices
        refreshFromProfile()
    }

    deinit {
        refreshTask?.cancel()
        changesTask?.cancel()
    }

    // MARK: - Actions

    public func viewAppeared() {
        refreshFromProfile()
        startRefreshListener()
        deviceMuteMonitor.start()
        updateTipParameters()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.state.shouldLoadThumbnails = true
        }
    }

    public func editButtonTapped() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        state.activeSheet = .editProfile
        editProfileViewModel = ProfileCreationViewModel(
            profileManager: profileManager,
            existingProfile: profile,
            dismiss: { [weak self] in
                self?.state.activeSheet = nil
                self?.editProfileViewModel = nil
            },
            onProfileCreated: { [weak self] updatedProfile in
                self?.refreshFromProfile()
            },
            onProfileDeleted: { [weak self] in
                self?.state.activeSheet = nil
                self?.editProfileViewModel = nil
                self?.state.profileWasDeleted = true
                Task { @MainActor [weak self] in
                    self?.onProfileDeleted?()
                }
            },
            albumTitleProvider: albumTitleProvider,
            albumAvailabilityProvider: { [photoService] in photoService.albumAvailability(for: $0) },
            notificationScheduler: notificationScheduler
        )
    }

    /// Creates the brushing screen's view model from the current profile, then pushes the screen.
    public func startBrushingButtonTapped() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        let services = brushingActivityServices
        brushingActivityViewModel = BrushingActivityViewModel(
            profileManager: profileManager,
            profile: profile,
            photoService: photoService,
            dismiss: { [weak self] in self?.state.navigateToBrushingActivity = false },
            onBrushingCompleted: { [weak self] in self?.brushingCompleted() },
            soundManager: services.makeSoundManager(),
            onSetIdleTimerDisabled: services.onSetIdleTimerDisabled,
            onObserveBackground: services.onObserveBackground,
            onRemoveBackgroundObserver: services.onRemoveBackgroundObserver,
            notificationScheduler: notificationScheduler,
            deviceMuteMonitor: deviceMuteMonitor,
            brushingDuration: services.brushingDuration(),
            controlStyle: services.brushingControlStyle()
        )
        state.navigateToBrushingActivity = true
    }

    /// Releases the brushing screen's view model after the screen goes away. A call for an older
    /// screen does nothing, so it cannot clear the view model of a newer brush.
    public func brushingActivityDisappeared(_ activityViewModel: BrushingActivityViewModel) {
        guard brushingActivityViewModel === activityViewModel else { return }
        brushingActivityViewModel = nil
    }

    public func saveStreakTapped() {
        tokensTapped()
    }

    public func tokensTapped() {
        guard profileManager.getProfile(by: profileId) != nil else { return }
        rewardsShopViewModel = RewardsShopViewModel(
            profileManager: profileManager,
            profileId: profileId,
            onPurchaseCompleted: { [weak self] _ in
                self?.rewardPurchased()
            },
            onDismiss: { [weak self] in
                self?.rewardsShopDismissed()
            }
        )
        state.activeSheet = .rewardsShop
    }

    public func rewardsShopDismissed() {
        state.activeSheet = nil
        rewardsShopViewModel = nil
    }

    public func rewardPurchased() {
        let opportunity = streakKeeperOpportunity
        refreshFromProfile()
        updateTipParameters()
        // When the purchase repaired the gap, the broken streak before it already celebrated
        // each milestone up to its length.
        var restoredStreakLength = 0
        if let opportunity, StreakCalculations.isDayComplete(
            opportunity.gapDay,
            events: profileManager.events(for: profileId),
            calendar: calendar
        ) {
            restoredStreakLength = opportunity.brokenStreakLength
        }
        checkStreakMilestone(restoredStreakLength: restoredStreakLength)
    }

    public func brushingCompleted() {
        refreshFromProfile()
        updateTipParameters()
        checkStreakMilestone()
    }

    public func statusMessageTapped(_ message: ViewState.StatusMessageModel) {
        switch message.action {
        case .chooseAlbum:
            state.activeSheet = .parentalGate
        case nil:
            break
        }
    }

    public func photoTapped(identifier: String) {
        state.fullscreenPhotoIdentifier = identifier
    }

    public func deleteEvent(_ event: BrushingEvent) {
        guard profileManager.getProfile(by: profileId) != nil else { return }
        profileManager.deleteEvent(event)
        refreshFromProfile()
        updateTipParameters()
    }

    public func fullscreenPhotoDismissed() {
        state.fullscreenPhotoIdentifier = nil
    }

    public func birthdayConfettiShown() {
        state.hasShownBirthdayConfetti = true
    }

    public func confettiFinished() {
        state.showConfetti = false
    }

    public func currentProfile() -> Profile? {
        profileManager.getProfile(by: profileId)
    }

    public func makeBrushingHistoryViewModel() -> BrushingHistoryViewModel? {
        guard profileManager.getProfile(by: profileId) != nil else {
            return nil
        }
        return BrushingHistoryViewModel(
            profileManager: profileManager,
            profileId: profileId,
            photoService: photoService,
            onEventsChanged: { [weak self] in
                self?.refreshFromProfile()
            }
        )
    }

    // MARK: - Private

    private func refreshFromProfile() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        state.profileName = profile.name
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.avatarImageData = profile.avatarImageData
        let profileEvents = profileManager.events(for: profileId)
        state.brushingEventCount = profileEvents.count
        let now = self.now
        state.isBirthday = BirthdayCheck.isBirthday(profile.birthday, referenceDate: now, calendar: calendar)
        state.todayBrushCount = StreakCalculations.todayBrushCount(
            from: profileEvents,
            referenceDate: now,
            calendar: calendar
        )
        let streak = StreakCalculations.currentStreak(from: profileEvents, referenceDate: now, calendar: calendar)
        state.currentStreak = streak
        state.tokenBalance = profileManager.tokenBalance(for: profileId)
        state.showsTokenBalance = profileEvents.count > 0
        state.showsViewAllActivity = profileEvents.count > 0
        state.statusMessages = makeStatusMessages(
            profileName: profile.name,
            isBirthday: state.isBirthday,
            albumAvailability: profile.selectedAlbumIdentifier.map { photoService.albumAvailability(for: $0) }
        )
        state.todayPrompt = makeTodayPrompt(
            todayBrushCount: state.todayBrushCount,
            currentStreak: streak
        )
        let opportunity = StreakKeeperCalculations.opportunity(
            events: profileEvents,
            referenceDate: now,
            calendar: calendar
        )
        streakKeeperOpportunity = opportunity
        state.streakKeeperPrompt = makeStreakKeeperPrompt(
            opportunity: opportunity,
            tokenBalance: state.tokenBalance,
            now: now
        )
        updateRecentEvents()
    }

    private func makeStreakKeeperPrompt(
        opportunity: StreakKeeperCalculations.Opportunity?,
        tokenBalance: Int,
        now: Date
    ) -> ViewState.StreakKeeperPromptModel? {
        guard let opportunity,
              StreakKeeperCalculations.isRecent(opportunity, referenceDate: now, calendar: calendar)
        else { return nil }

        let cost = RewardItem.streakKeeper.cost
        let dayName = RelativeDayCalculations.dayName(for: opportunity.gapDay, now: now, calendar: calendar)
        let title = "Your \(opportunity.brokenStreakLength)-day streak broke"

        if tokenBalance >= cost {
            return ViewState.StreakKeeperPromptModel(
                title: title,
                subtitle: "\(dayName) was missed. Use a Streak Keeper (\(cost) tokens) to bring it back to \(opportunity.resultingStreakLength) days.",
                buttonTitle: "Save Streak",
                canAfford: true
            )
        }
        return ViewState.StreakKeeperPromptModel(
            title: title,
            subtitle: "\(dayName) was missed. Earn \(cost - tokenBalance) more tokens for a Streak Keeper to bring it back.",
            buttonTitle: "View Rewards Shop",
            canAfford: false
        )
    }

    private func updateRecentEvents() {
        guard profileManager.getProfile(by: profileId) != nil else { return }
        let sorted = profileManager.events(for: profileId)
        let now = self.now
        let calendar = self.calendar
        todayBrushingEvents = sorted.filter { calendar.isDate($0.timestamp, inSameDayAs: now) }
        previousBrushingEvents = Array(
            sorted.filter { !calendar.isDate($0.timestamp, inSameDayAs: now) }
                .prefix(Constants.recentBrushingEventsLimit)
        )
    }

    private func updateTipParameters() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        let hasReminders = profile.brushingReminder.morningEnabled || profile.brushingReminder.eveningEnabled
        onUpdateTipParameters?(profileManager.events(for: profileId).count, hasReminders)
    }

    private func checkStreakMilestone(restoredStreakLength: Int = 0) {
        guard profileManager.getProfile(by: profileId) != nil else { return }
        let events = profileManager.events(for: profileId)
        let now = self.now
        let record = profileManager.milestoneRecord(for: profileId)
        let evaluation = StreakMilestoneCalculations.evaluate(
            currentStreak: StreakCalculations.currentStreak(from: events, referenceDate: now, calendar: calendar),
            currentStreakStart: StreakMilestoneCalculations.streakStart(
                events: events,
                referenceDate: now,
                calendar: calendar
            ),
            record: record,
            restoredStreakLength: restoredStreakLength,
            calendar: calendar
        )
        if evaluation.record != record {
            profileManager.setMilestoneRecord(evaluation.record, for: profileId)
        }
        if let milestone = evaluation.milestone {
            state.streakMilestoneMessage = milestone.message
            withAnimation {
                state.showStreakMilestone = true
                state.showConfetti = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                self?.state.showConfetti = false
            }
        }
    }

    /// - Parameter albumAvailability: Nil when the profile has no album.
    private func makeStatusMessages(
        profileName: String,
        isBirthday: Bool,
        albumAvailability: AlbumAvailability?
    ) -> [ViewState.StatusMessageModel] {
        var messages: [ViewState.StatusMessageModel] = []

        // The album identifier came from another device by iCloud sync. Keep it, because the
        // album is still on that device. Ask for an album on this device.
        if albumAvailability == .notFound {
            messages.append(
                ViewState.StatusMessageModel(
                    id: "albumNotFound",
                    text: "Choose \(profileName)'s album on this iPhone",
                    systemImage: "photo.on.rectangle.angled",
                    tone: .warning,
                    action: .chooseAlbum
                )
            )
        }

        if isBirthday {
            messages.append(
                ViewState.StatusMessageModel(
                    id: "birthday",
                    text: "Happy Birthday, \(profileName)!",
                    systemImage: "birthday.cake",
                    tone: .success
                )
            )
        }

        return messages
    }

    private func makeTodayPrompt(
        todayBrushCount: Int,
        currentStreak: Int
    ) -> ViewState.TodayPromptModel {
        if currentStreak > 0 {
            if todayBrushCount >= 2 {
                return ViewState.TodayPromptModel(
                    title: "Great job continuing your \(currentStreak)-day streak",
                    subtitle: "Today's brushing is complete.",
                    systemImage: "flame.fill",
                    tone: .accent,
                    buttonTitle: "Brush Again Anyway"
                )
            }

            return ViewState.TodayPromptModel(
                title: "Brush to continue your \(currentStreak)-day streak",
                subtitle: "Keep the streak alive with today's next brush.",
                systemImage: "flame.fill",
                tone: .accent,
                buttonTitle: "Start Brushing"
            )
        }

        if todayBrushCount == 1 {
            return ViewState.TodayPromptModel(
                title: "Brush again today to start a streak",
                subtitle: nil,
                systemImage: "sparkles",
                tone: .accent,
                buttonTitle: "Start Brushing"
            )
        }

        return ViewState.TodayPromptModel(
            title: "Brush twice a day",
            subtitle: nil,
            systemImage: "sparkles",
            tone: .accent,
            buttonTitle: "Start Brushing"
        )
    }
}

extension ProfileDetailViewModel {
    /// Starts the listeners for the life of the view model. Each day signal and each database
    /// change refreshes the screen state.
    ///
    /// A database change only refreshes. It never checks for a streak milestone, so a brush
    /// that arrives from another device shows no celebration. Only `brushingCompleted()` and
    /// `rewardPurchased()` check for a milestone.
    fileprivate func startRefreshListener() {
        guard refreshTask == nil else { return }
        let signals = refreshSignal.signals()
        refreshTask = Task { [weak self] in
            for await _ in signals {
                guard let self else { return }
                self.refreshFromProfile()
            }
        }
        let changes = profileManager.changes()
        changesTask = Task { [weak self] in
            for await _ in changes {
                guard let self else { return }
                self.refreshFromProfile()
            }
        }
    }
}
