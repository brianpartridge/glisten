//
//  ProfileDetailViewModel.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData
import SwiftUI

// Too long. A later PR splits it. AGENTS.md "Lint" lists each such file.
// swiftlint:disable file_length

@MainActor @Observable
public final class ProfileDetailViewModel { // swiftlint:disable:this type_body_length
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

        /// The values that the TipKit rules read.
        public struct TipParameters: Equatable, Sendable {
            public let brushingEventCount: Int
            public let hasReminders: Bool

            public init(brushingEventCount: Int, hasReminders: Bool) {
                self.brushingEventCount = brushingEventCount
                self.hasReminders = hasReminders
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
        /// Nil until the profile is read.
        public var tipParameters: TipParameters?

        public init() {}
    }

    /// The screen state. The values that come from the database are computed from the
    /// observed fetch (`summary`), so they update on each committed change, also a change from
    /// iCloud sync. The other values, for example the sheet, are stored.
    public var state: ViewState {
        get {
            var state = storedState
            summary?.apply(to: &state)
            return state
        }
        set { storedState = newValue }
    }
    public var editProfileViewModel: ProfileCreationViewModel?
    public var rewardsShopViewModel: RewardsShopViewModel?
    public let muteWarningViewModel: MuteWarningViewModel
    /// The brushing screen's view model. It exists from the start of a brush until the screen goes away.
    public var brushingActivityViewModel: BrushingActivityViewModel?
    public var todayBrushingEvents: [BrushingEvent] { summary?.todayBrushingEvents ?? [] }
    public var previousBrushingEvents: [BrushingEvent] { summary?.previousBrushingEvents ?? [] }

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
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    @ObservationIgnored @Dependency(\.glistenLog) private var log
    @ObservationIgnored @Dependency(\.refreshSignal) private var refreshSignal
    @ObservationIgnored @Dependency(\.continuousClock) private var clock
    /// The profile, its events, and its token balance. The fetch observes the three tables.
    @ObservationIgnored @Fetch var activity: ProfileActivityRequest.Value
    /// The album entries of the profile (issue #96). The album check reads them.
    @ObservationIgnored @FetchAll var albumSelections: [ProfileAlbumSelection]
    /// The result of the last album check, with the input that it checked.
    var checkedAlbum: (input: AlbumCheckKey.Input, availability: AlbumAvailability?)?
    private var storedState = ViewState()
    /// The "now" of the day-based state. A refresh sets it: the init, `task()`, `pageSelected()`,
    /// a refresh signal, and each action of this screen. A database change does not set it.
    private var refreshedAt = Date.distantPast
    /// Counts the refreshes, so a refresh also checks the album again (`albumCheckKey`).
    private(set) var refreshGeneration = 0
    /// Counts the photo taps and dismissals. An async photo open publishes only when no newer
    /// tap or dismissal came while Photos mapped its identifier.
    @ObservationIgnored var photoRequest = 0
    @ObservationIgnored private var summaryCache: (key: SummaryKey, summary: Summary)?
    public init(
        profileId: UUID,
        photoService: any PhotoService,
        onProfileDeleted: (() -> Void)? = nil,
        onUpdateTipParameters: ((Int, Bool) -> Void)? = nil,
        deviceMuteMonitor: DeviceMuteMonitor = DeviceMuteMonitor(),
        albumTitleProvider: ((String) -> String?)? = nil,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler(),
        brushingActivityServices: BrushingActivityServices = BrushingActivityServices()
    ) {
        self.profileId = profileId
        self.photoService = photoService
        self.onProfileDeleted = onProfileDeleted
        self.onUpdateTipParameters = onUpdateTipParameters
        self.deviceMuteMonitor = deviceMuteMonitor
        self.muteWarningViewModel = MuteWarningViewModel(deviceMuteMonitor: deviceMuteMonitor)
        self.albumTitleProvider = albumTitleProvider
        self.notificationScheduler = notificationScheduler
        self.brushingActivityServices = brushingActivityServices
        _activity = Fetch(wrappedValue: ProfileActivityRequest.Value(), ProfileActivityRequest(profileID: profileId))
        _albumSelections = FetchAll(ProfileAlbumSelection.forProfile(profileId))
        refreshFromProfile()
    }

    // MARK: - Actions

    /// The view runs it with `.task`, and SwiftUI cancels it when the view goes away. It
    /// refreshes the day-based state, starts the mute monitor, and loads the thumbnails after
    /// 0.4 s. Then each refresh signal refreshes the day-based state until the cancel.
    ///
    /// A pager page off the screen stops listening. When it shows again, this runs again and
    /// refreshes first, so a new day still shows.
    ///
    /// A database change reaches the screen only through the fetch. It never checks for a
    /// streak milestone, so a brush that arrives from another device shows no celebration.
    /// Only `brushingCompleted()` and `rewardPurchased()` check for a milestone. They read the
    /// events in the write transaction of `StreakMilestoneWrites.evaluate`, because the fetch
    /// can still hold the value from before the write.
    public func task() async {
        let signals = refreshSignal.signals()
        refreshFromProfile()
        deviceMuteMonitor.start()
        if !state.shouldLoadThumbnails {
            do {
                try await clock.sleep(for: .milliseconds(400))
            } catch {
                return
            }
            state.shouldLoadThumbnails = true
        }
        for await _ in signals {
            refreshFromProfile()
        }
    }

    /// The pager calls it when this page becomes the selected page. A page next to the
    /// selected page can stay alive, so its `task()` does not run again.
    public func pageSelected() {
        refreshFromProfile()
    }

    public func editButtonTapped() {
        guard let profile = activity.profile else { return }
        state.activeSheet = .editProfile
        editProfileViewModel = ProfileCreationViewModel(
            existingProfile: profile,
            dismiss: { [weak self] in
                self?.state.activeSheet = nil
                self?.editProfileViewModel = nil
            },
            onProfileCreated: { [weak self] _ in
                await self?.profileEdited()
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
            photoService: photoService,
            notificationScheduler: notificationScheduler
        )
    }

    /// Creates the brushing screen's view model from the current profile, then pushes the screen.
    public func startBrushingButtonTapped() {
        guard let profile = activity.profile else { return }
        let services = brushingActivityServices
        brushingActivityViewModel = BrushingActivityViewModel(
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
        guard activity.profile != nil else { return }
        rewardsShopViewModel = RewardsShopViewModel(
            profileId: profileId,
            onPurchaseCompleted: { [weak self] purchase in
                self?.rewardPurchased(purchase)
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

    /// Refreshes after a purchase and checks for a streak milestone.
    ///
    /// The Streak Keeper gap and the state of the gap day come from `purchase`, the value of the
    /// redeem transaction. A snapshot from an earlier refresh can be stale, for example after a
    /// sync added events.
    public func rewardPurchased(_ purchase: RewardPurchase) {
        refreshFromProfile()
        // When the purchase repaired the gap, the broken streak before it already celebrated
        // each milestone up to its length. The check confirms the gap day again in its own
        // transaction.
        var repairedGap: StreakKeeperCalculations.Opportunity?
        switch purchase {
        case .streakKeeper(let redemption):
            if redemption.isGapDayComplete {
                repairedGap = redemption.opportunity
            }
        }
        checkStreakMilestone(repairedGap: repairedGap)
    }

    /// Loads the screen fetch again after the edit sheet saves, before the sheet closes. So a
    /// brush right after the edit uses the new values, for example the reveal style. A failed
    /// load is logged, and the fetch then updates later.
    func profileEdited() async {
        await log.withErrorLogging(.database, "The profile load after an edit failed.") {
            try await $activity.load()
        }
        refreshFromProfile()
    }

    /// Refreshes the day-based state after a brush saved, then checks for a streak milestone
    /// with `StreakMilestoneWrites.evaluate` in its own write transaction. That write can store
    /// a new milestone record and show the celebration. A failed check is logged.
    public func brushingCompleted() {
        refreshFromProfile()
        checkStreakMilestone()
    }

    /// Sends the tip parameters of this screen to the TipKit rules. The view calls it when
    /// `state.tipParameters` changes, also after a change from iCloud sync. In the pager, only
    /// the selected page sends.
    public func tipParametersChanged() {
        guard let tipParameters = state.tipParameters else { return }
        onUpdateTipParameters?(tipParameters.brushingEventCount, tipParameters.hasReminders)
    }

    public func statusMessageTapped(_ message: ViewState.StatusMessageModel) {
        switch message.action {
        case .chooseAlbum:
            state.activeSheet = .parentalGate
        case nil:
            break
        }
    }

    /// Deletes the event in its own write transaction, then refreshes. The ledger entries of the
    /// event stay. A failed delete is logged.
    public func deleteEvent(_ event: BrushingEvent) {
        guard activity.profile != nil else { return }
        database.write(logging: log, "The event delete failed.") { try EventWrites.delete(event.id, in: $0) }
        refreshFromProfile()
    }

    public func birthdayConfettiShown() {
        state.hasShownBirthdayConfetti = true
    }

    public func confettiFinished() {
        state.showConfetti = false
    }

    /// The profile from the screen fetch. Nil after a delete.
    public func currentProfile() -> Profile? {
        activity.profile
    }

    public func makeBrushingHistoryViewModel() -> BrushingHistoryViewModel? {
        guard activity.profile != nil else {
            return nil
        }
        return BrushingHistoryViewModel(
            profileId: profileId,
            photoService: photoService,
            onEventsChanged: { [weak self] in
                self?.refreshFromProfile()
            }
        )
    }

    // MARK: - Private

    /// Sets the "now" of the day-based state. The values from the database come from the
    /// fetch, so this does not read them.
    private func refreshFromProfile() {
        let now = self.now
        refreshedAt = now
        refreshGeneration += 1
    }

    private struct SummaryKey: Equatable {
        let activity: ProfileActivityRequest.Value
        let refreshedAt: Date
        let albumAvailability: AlbumAvailability?
    }

    /// The summary of the fetched value at the last refresh date. When the profile is not in
    /// the database, it keeps the last summary, so a deleted profile keeps its last state.
    private var summary: Summary? {
        let key = SummaryKey(activity: activity, refreshedAt: refreshedAt, albumAvailability: currentAlbumAvailability)
        if let summaryCache, summaryCache.key == key {
            return summaryCache.summary
        }
        guard let profile = key.activity.profile else { return summaryCache?.summary }
        let summary = Self.summary(
            profile: profile,
            events: key.activity.events,
            tokenBalance: key.activity.tokenBalance,
            albumAvailability: key.albumAvailability,
            now: key.refreshedAt,
            calendar: calendar
        )
        summaryCache = (key, summary)
        return summary
    }

    nonisolated static func makeStreakKeeperPrompt(
        opportunity: StreakKeeperCalculations.Opportunity?,
        tokenBalance: Int,
        now: Date,
        calendar: Calendar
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
                // A user-facing string stays on one line, so a search finds it.
                // swiftlint:disable:next line_length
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

    /// Reads the events and the record, and stores the new record, in one write transaction
    /// after the caller's own write. The fetch can still hold the value from before that write,
    /// so this does not read it.
    private func checkStreakMilestone(repairedGap: StreakKeeperCalculations.Opportunity? = nil) {
        let (profileId, now, calendar) = (profileId, now, calendar)
        let milestone = database.write(logging: log, "The streak milestone check failed.") { db in
            try StreakMilestoneWrites.evaluate(
                profileID: profileId,
                now: now,
                calendar: calendar,
                repairedGap: repairedGap,
                in: db
            )
        } ?? nil
        if let milestone {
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

    nonisolated static func makeTodayPrompt(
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

// MARK: - Summary

extension ProfileDetailViewModel {
    /// The state that comes from the database, computed from one fetched value.
    struct Summary: Equatable, Sendable {
        var profileName: String
        var profileTintColorRawValue: String
        var avatarImageData: Data?
        var brushingEventCount: Int
        var isBirthday: Bool
        var todayBrushCount: Int
        var currentStreak: Int
        var tokenBalance: Int
        var showsTokenBalance: Bool
        var showsViewAllActivity: Bool
        var statusMessages: [ViewState.StatusMessageModel]
        var todayPrompt: ViewState.TodayPromptModel
        var streakKeeperPrompt: ViewState.StreakKeeperPromptModel?
        var tipParameters: ViewState.TipParameters
        var todayBrushingEvents: [BrushingEvent]
        var previousBrushingEvents: [BrushingEvent]

        func apply(to state: inout ViewState) {
            state.profileName = profileName
            state.profileTintColorRawValue = profileTintColorRawValue
            state.avatarImageData = avatarImageData
            state.brushingEventCount = brushingEventCount
            state.isBirthday = isBirthday
            state.todayBrushCount = todayBrushCount
            state.currentStreak = currentStreak
            state.tokenBalance = tokenBalance
            state.showsTokenBalance = showsTokenBalance
            state.showsViewAllActivity = showsViewAllActivity
            state.statusMessages = statusMessages
            state.todayPrompt = todayPrompt
            state.streakKeeperPrompt = streakKeeperPrompt
            state.tipParameters = tipParameters
        }
    }

    /// Computes the screen state from the fetched profile, its events (the newest first), and
    /// its token balance, for the day of `now`.
    /// - Parameter albumAvailability: Nil when the profile has no album.
    nonisolated static func summary(
        profile: Profile,
        events: [BrushingEvent],
        tokenBalance: Int,
        albumAvailability: AlbumAvailability?,
        now: Date,
        calendar: Calendar
    ) -> Summary {
        let isBirthday = BirthdayCheck.isBirthday(profile.birthday, referenceDate: now, calendar: calendar)
        let todayBrushCount = StreakCalculations.todayBrushCount(from: events, referenceDate: now, calendar: calendar)
        let streak = StreakCalculations.currentStreak(from: events, referenceDate: now, calendar: calendar)
        let opportunity = StreakKeeperCalculations.opportunity(events: events, referenceDate: now, calendar: calendar)
        let todayEvents = events.filter { calendar.isDate($0.timestamp, inSameDayAs: now) }
        let previousEvents = events.filter { !calendar.isDate($0.timestamp, inSameDayAs: now) }
            .prefix(Constants.recentBrushingEventsLimit)
        return Summary(
            profileName: profile.name,
            profileTintColorRawValue: profile.tintColor.rawValue,
            avatarImageData: profile.avatarImageData,
            brushingEventCount: events.count,
            isBirthday: isBirthday,
            todayBrushCount: todayBrushCount,
            currentStreak: streak,
            tokenBalance: tokenBalance,
            showsTokenBalance: !events.isEmpty,
            showsViewAllActivity: !events.isEmpty,
            statusMessages: makeStatusMessages(
                profileName: profile.name,
                isBirthday: isBirthday,
                albumAvailability: albumAvailability
            ),
            todayPrompt: makeTodayPrompt(todayBrushCount: todayBrushCount, currentStreak: streak),
            streakKeeperPrompt: makeStreakKeeperPrompt(
                opportunity: opportunity,
                tokenBalance: tokenBalance,
                now: now,
                calendar: calendar
            ),
            tipParameters: ViewState.TipParameters(
                brushingEventCount: events.count,
                hasReminders: profile.brushingReminder.morningEnabled || profile.brushingReminder.eveningEnabled
            ),
            todayBrushingEvents: todayEvents,
            previousBrushingEvents: Array(previousEvents)
        )
    }
}
