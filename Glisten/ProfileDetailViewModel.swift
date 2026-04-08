//
//  ProfileDetailViewModel.swift
//  Glisten
//

import Foundation
import TipKit
import UserNotifications

@MainActor @Observable
final class ProfileDetailViewModel {
    struct Constants {
        static let recentBrushingEventsLimit: Int = 3
    }

    var state = ProfileDetailView.ViewState()
    var editProfileViewModel: ProfileCreationViewModel?
    var todayBrushingEvents: [BrushingEvent] = []
    var previousBrushingEvents: [BrushingEvent] = []

    let profileManager: ProfileManager
    let photoService: PhotoService
    private let profileId: UUID
    private let onProfileDeleted: (() -> Void)?

    var hasMorePreviousEvents: Bool {
        guard let profile = profileManager.getProfile(by: profileId) else { return false }
        let nonTodayCount = profile.brushingEvents.filter { !Calendar.current.isDateInToday($0.timestamp) }.count
        return nonTodayCount > Constants.recentBrushingEventsLimit
    }

    init(
        profileManager: ProfileManager,
        profileId: UUID,
        photoService: PhotoService,
        onProfileDeleted: (() -> Void)? = nil
    ) {
        self.profileManager = profileManager
        self.profileId = profileId
        self.photoService = photoService
        self.onProfileDeleted = onProfileDeleted
        refreshFromProfile()
    }

    // MARK: - Actions

    func viewAppeared() {
        updateRecentEvents()
        checkMuteState()
        updateTipParameters()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.state.shouldLoadThumbnails = true
        }
    }

    func editButtonTapped() {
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
            }
        )
    }

    func brushingCompleted() {
        refreshFromProfile()
        updateTipParameters()
        checkStreakMilestone()
    }

    func photoTapped(identifier: String) {
        state.fullscreenPhotoIdentifier = identifier
    }

    func deleteEvent(_ event: BrushingEvent) {
        guard var profile = profileManager.getProfile(by: profileId) else { return }
        profile.brushingEvents.removeAll { $0.id == event.id }
        profileManager.updateProfile(profile)
        refreshFromProfile()
        updateTipParameters()
    }

    func fullscreenPhotoDismissed() {
        state.fullscreenPhotoIdentifier = nil
    }

    func birthdayConfettiShown() {
        state.hasShownBirthdayConfetti = true
    }

    func confettiFinished() {
        state.showConfetti = false
    }

    func currentProfile() -> Profile? {
        profileManager.getProfile(by: profileId)
    }

    func makeBrushingHistoryViewModel() -> BrushingHistoryViewModel? {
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
        state.brushingEventCount = profile.brushingEvents.count
        state.isBirthday = BirthdayCheck.isBirthday(profile.birthday)
        state.todayBrushCount = StreakCalculations.todayBrushCount(from: profile.brushingEvents)
        let streak = StreakCalculations.currentStreak(from: profile.brushingEvents)
        state.currentStreak = streak
        state.statusMessages = makeStatusMessages(
            profileName: profile.name,
            isBirthday: state.isBirthday,
            isMuted: state.isMuted
        )
        state.todayPrompt = makeTodayPrompt(
            todayBrushCount: state.todayBrushCount,
            currentStreak: streak
        )
        if streak == 0 {
            saveCelebratedMilestone(0, for: profileId)
        }
        updateRecentEvents()
    }

    private func updateRecentEvents() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        let sorted = profile.brushingEvents.sorted(by: { $0.timestamp > $1.timestamp })
        todayBrushingEvents = sorted.filter { Calendar.current.isDateInToday($0.timestamp) }
        previousBrushingEvents = Array(
            sorted.filter { !Calendar.current.isDateInToday($0.timestamp) }
                .prefix(Constants.recentBrushingEventsLimit)
        )
    }

    private func updateTipParameters() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        StartBrushingTip.brushingEventCount = profile.brushingEvents.count
        AddMorePhotosTip.brushingEventCount = profile.brushingEvents.count
        SetUpRemindersTip.brushingEventCount = profile.brushingEvents.count
        SetUpRemindersTip.hasRemindersEnabled = profile.brushingReminder.morningEnabled || profile.brushingReminder.eveningEnabled
    }

    private func checkStreakMilestone() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        let streak = StreakCalculations.currentStreak(from: profile.brushingEvents)
        let lastCelebrated = lastCelebratedMilestone(for: profileId)
        if let milestone = StreakMilestoneCalculations.milestoneToShow(currentStreak: streak, lastCelebratedMilestone: lastCelebrated) {
            saveCelebratedMilestone(milestone.days, for: profileId)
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

    private func lastCelebratedMilestone(for profileId: UUID) -> Int {
        UserDefaults.standard.integer(forKey: "streakMilestone.\(profileId.uuidString)")
    }

    private func saveCelebratedMilestone(_ milestone: Int, for profileId: UUID) {
        UserDefaults.standard.set(milestone, forKey: "streakMilestone.\(profileId.uuidString)")
    }

    private func checkMuteState() {
        Mute.shared.notify = { [weak self] muted in
            self?.state.isMuted = muted
            self?.state.statusMessages = self?.makeStatusMessages(
                profileName: self?.state.profileName ?? "",
                isBirthday: self?.state.isBirthday ?? false,
                isMuted: muted
            ) ?? []
        }
        Mute.shared.check()
    }

    private func makeStatusMessages(
        profileName: String,
        isBirthday: Bool,
        isMuted: Bool
    ) -> [ProfileDetailView.ViewState.StatusMessageModel] {
        var messages: [ProfileDetailView.ViewState.StatusMessageModel] = []

        if isBirthday {
            messages.append(
                ProfileDetailView.ViewState.StatusMessageModel(
                    id: "birthday",
                    text: "Happy Birthday, \(profileName)!",
                    systemImage: "birthday.cake",
                    tone: .success
                )
            )
        }

        if isMuted {
            messages.append(
                ProfileDetailView.ViewState.StatusMessageModel(
                    id: "muted",
                    text: "Your device is muted",
                    systemImage: "speaker.slash.fill",
                    tone: .warning
                )
            )
        }

        return messages
    }

    private func makeTodayPrompt(
        todayBrushCount: Int,
        currentStreak: Int
    ) -> ProfileDetailView.ViewState.TodayPromptModel {
        if currentStreak > 0 {
            if todayBrushCount >= 2 {
                return ProfileDetailView.ViewState.TodayPromptModel(
                    title: "Great job continuing your \(currentStreak)-day streak",
                    subtitle: "Today's brushing is complete.",
                    systemImage: "flame.fill",
                    tone: .accent,
                    buttonTitle: "Brush Again Anyway"
                )
            }

            return ProfileDetailView.ViewState.TodayPromptModel(
                title: "Brush to continue your \(currentStreak)-day streak",
                subtitle: "Keep the streak alive with today's next brush.",
                systemImage: "flame.fill",
                tone: .accent,
                buttonTitle: "Start Brushing"
            )
        }

        if todayBrushCount == 1 {
            return ProfileDetailView.ViewState.TodayPromptModel(
                title: "Brush again today to start a streak",
                subtitle: nil,
                systemImage: "sparkles",
                tone: .accent,
                buttonTitle: "Start Brushing"
            )
        }

        return ProfileDetailView.ViewState.TodayPromptModel(
            title: "Brush twice a day",
            subtitle: nil,
            systemImage: "sparkles",
            tone: .accent,
            buttonTitle: "Start Brushing"
        )
    }

    #if targetEnvironment(simulator)
    func scheduleTestNotification() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        Task {
            let granted = await NotificationScheduler.shared.requestPermissionIfNeeded()
            guard granted else { return }

            let message = NotificationCalculations.randomMessage(for: "evening", profileName: profile.name)
            let content = UNMutableNotificationContent()
            content.title = message.title
            content.body = message.body
            content.sound = .default
            content.userInfo = NotificationScheduler.notificationUserInfo(profileId: profileId, period: "test")

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
            let request = UNNotificationRequest(identifier: "glisten.test.\(profileId.uuidString)", content: content, trigger: trigger)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }
    #endif
}
