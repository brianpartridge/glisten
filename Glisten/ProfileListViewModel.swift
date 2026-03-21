//
//  ProfileListViewModel.swift
//  Glisten
//

import Foundation

@MainActor @Observable
final class ProfileListViewModel {
    var state = ProfileListView.ViewState()
    var profileCreationViewModel: ProfileCreationViewModel?
    var profileTransferViewModel: ProfileTransferViewModel?
    var profiles: [Profile] = []

    let profileManager: ProfileManager
    let navigationStore: NavigationStore

    init(profileManager: ProfileManager, navigationStore: NavigationStore) {
        self.profileManager = profileManager
        self.navigationStore = navigationStore
        refreshProfiles()
        autoSelectSingleProfile()
    }

    // MARK: - Actions

    func addProfileButtonTapped() {
        state.activeSheet = .createProfile
        profileCreationViewModel = ProfileCreationViewModel(
            profileManager: profileManager,
            dismiss: { [weak self] in
                self?.dismissCreationSheet()
            },
            onProfileCreated: { [weak self] profile in
                self?.profileCreated(profile)
            }
        )
    }

    func profileSelected(_ profile: Profile) {
        navigationStore.selectedProfileId = profile.id
        navigationStore.shouldNavigateToDetail = true
    }

    func makeProfileDetailViewModel(for profileId: UUID) -> ProfileDetailViewModel {
        ProfileDetailViewModel(
            profileManager: profileManager,
            profileId: profileId,
            photoService: PhotoService(),
            onProfileDeleted: { [weak self] in
                self?.navigationStore.clearNavigation()
            }
        )
    }

    func transferButtonTapped() {
        profileTransferViewModel = ProfileTransferViewModel(
            profileManager: profileManager,
            dismiss: { [weak self] in
                self?.dismissTransferSheet()
            }
        )
        state.activeSheet = .transfer
    }

    func refreshProfiles() {
        profiles = profileManager.profiles
    }

    func navigateToProfile(id: UUID) {
        refreshProfiles()
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        profileSelected(profile)
    }

    #if targetEnvironment(simulator)
    func duplicateProfile(_ profile: Profile) {
        let copy = Profile(
            name: "\(profile.name) COPY",
            birthday: profile.birthday,
            avatarImageData: profile.avatarImageData,
            selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
            imageRevealStyle: profile.imageRevealStyle,
            tintColor: profile.tintColor,
            brushingEvents: profile.brushingEvents,
            brushingReminder: profile.brushingReminder
        )
        profileManager.addProfile(copy)
        refreshProfiles()
    }
    #endif

    func checkOnboardingCreate() {
        if navigationStore.shouldShowOnboardingCreate {
            navigationStore.shouldShowOnboardingCreate = false
            addProfileButtonTapped()
        }
    }

    // MARK: - Private

    private func dismissTransferSheet() {
        state.activeSheet = nil
        profileTransferViewModel = nil
        refreshProfiles()
    }

    private func dismissCreationSheet() {
        state.activeSheet = nil
        profileCreationViewModel = nil
        refreshProfiles()
    }

    private func autoSelectSingleProfile() {
        if profiles.count == 1, let profile = profiles.first {
            profileSelected(profile)
        }
    }

    private func profileCreated(_ profile: Profile) {
        refreshProfiles()
        profileSelected(profile)
    }
}
