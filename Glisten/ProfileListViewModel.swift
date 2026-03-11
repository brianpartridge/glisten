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

    init(profileManager: ProfileManager) {
        self.profileManager = profileManager
        refreshProfiles()
    }

    // MARK: - Actions

    func addProfileButtonTapped() {
        state.showingCreateProfile = true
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
        state.selectedProfile = profile
        state.shouldNavigateToDetail = true
    }

    func makeProfileDetailViewModel(for profileId: UUID) -> ProfileDetailViewModel {
        ProfileDetailViewModel(
            profileManager: profileManager,
            profileId: profileId,
            photoService: PhotoService(),
            onProfileDeleted: { [weak self] in
                self?.state.shouldNavigateToDetail = false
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
        state.showingTransfer = true
    }

    func refreshProfiles() {
        profiles = profileManager.profiles
    }

    // MARK: - Private

    private func dismissTransferSheet() {
        state.showingTransfer = false
        profileTransferViewModel = nil
        refreshProfiles()
    }

    private func dismissCreationSheet() {
        state.showingCreateProfile = false
        profileCreationViewModel = nil
        refreshProfiles()
    }

    private func profileCreated(_ profile: Profile) {
        refreshProfiles()
        state.selectedProfile = profile
        state.shouldNavigateToDetail = true
    }
}
