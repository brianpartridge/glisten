//
//  ProfileDetailViewModel.swift
//  Glisten
//

import Foundation

@MainActor @Observable
final class ProfileDetailViewModel {
    struct Constants {
        static let recentBrushingEventsLimit: Int = 3
    }

    var state = ProfileDetailView.ViewState()
    var editProfileViewModel: ProfileCreationViewModel?
    var recentBrushingEvents: [BrushingEvent] = []

    let profileManager: ProfileManager
    let photoService: PhotoService
    private let profileId: UUID
    private let onProfileDeleted: (() -> Void)?

    var hasMoreBrushingEvents: Bool {
        state.brushingEventCount > Constants.recentBrushingEventsLimit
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.state.shouldLoadThumbnails = true
        }
    }

    func editButtonTapped() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        state.showingEditProfile = true
        editProfileViewModel = ProfileCreationViewModel(
            profileManager: profileManager,
            existingProfile: profile,
            dismiss: { [weak self] in
                self?.state.showingEditProfile = false
                self?.editProfileViewModel = nil
            },
            onProfileCreated: { [weak self] updatedProfile in
                self?.refreshFromProfile()
            },
            onProfileDeleted: { [weak self] in
                self?.state.profileWasDeleted = true
                self?.onProfileDeleted?()
            }
        )
    }

    func brushingCompleted() {
        refreshFromProfile()
    }

    func photoTapped(identifier: String) {
        state.selectedPhotoIdentifier = identifier
        state.showingFullscreenPhoto = true
    }

    func fullscreenPhotoDismissed() {
        state.showingFullscreenPhoto = false
        state.selectedPhotoIdentifier = nil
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
        guard let profile = profileManager.getProfile(by: profileId) else {
            return nil
        }
        return BrushingHistoryViewModel(profile: profile, photoService: photoService)
    }

    // MARK: - Private

    private func refreshFromProfile() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        state.profileName = profile.name
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.avatarImageData = profile.avatarImageData
        state.brushingEventCount = profile.brushingEvents.count
        state.isBirthday = BirthdayCheck.isBirthday(profile.birthday)
        state.hasMoreBrushingEvents = profile.brushingEvents.count > Constants.recentBrushingEventsLimit
        state.todayBrushCount = StreakCalculations.todayBrushCount(from: profile.brushingEvents)
        state.currentStreak = StreakCalculations.currentStreak(from: profile.brushingEvents)
        state.longestStreak = StreakCalculations.longestStreak(from: profile.brushingEvents)
        updateRecentEvents()
    }

    private func updateRecentEvents() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        recentBrushingEvents = Array(
            profile.brushingEvents
                .sorted(by: { $0.timestamp > $1.timestamp })
                .prefix(Constants.recentBrushingEventsLimit)
        )
    }

    private func checkMuteState() {
        Mute.shared.notify = { [weak self] muted in
            self?.state.isMuted = muted
        }
        Mute.shared.check()
    }
}
