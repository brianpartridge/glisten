//
//  ProfileCreationViewModel.swift
//  Glisten
//

import UIKit

@MainActor @Observable
final class ProfileCreationViewModel: Identifiable {
    let id = UUID()
    var state = ProfileCreationView.ViewState()
    var avatarImage: UIImage?

    private let profileManager: ProfileManager
    private let existingProfile: Profile?
    private let dismiss: () -> Void
    private let onProfileCreated: ((Profile) -> Void)?
    private let onProfileDeleted: (() -> Void)?

    var canSave: Bool {
        !state.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && avatarImage != nil
    }

    init(
        profileManager: ProfileManager,
        existingProfile: Profile? = nil,
        dismiss: @escaping () -> Void,
        onProfileCreated: ((Profile) -> Void)? = nil,
        onProfileDeleted: (() -> Void)? = nil
    ) {
        self.profileManager = profileManager
        self.existingProfile = existingProfile
        self.dismiss = dismiss
        self.onProfileCreated = onProfileCreated
        self.onProfileDeleted = onProfileDeleted

        if let profile = existingProfile {
            state.name = profile.name
            state.birthday = profile.birthday
            state.avatarImageData = profile.avatarImageData
            state.selectedAlbumIdentifier = profile.selectedAlbumIdentifier
            state.imageRevealStyle = profile.imageRevealStyle
            state.tintColor = profile.tintColor
            state.brushingReminder = profile.brushingReminder
            state.isEditMode = true
            avatarImage = profile.avatarImage

            if let albumId = profile.selectedAlbumIdentifier {
                state.selectedAlbumTitle = PhotoService().getAlbumTitle(for: albumId)
            }
        }
    }

    // MARK: - Actions

    func saveButtonTapped() {
        let trimmedName = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let imageData = avatarImage?.jpegData(compressionQuality: 0.8)

        if let existing = existingProfile {
            let updatedProfile = Profile(
                id: existing.id,
                name: trimmedName,
                birthday: state.birthday,
                avatarImageData: imageData,
                selectedAlbumIdentifier: state.selectedAlbumIdentifier,
                imageRevealStyle: state.imageRevealStyle,
                tintColor: state.tintColor,
                brushingEvents: existing.brushingEvents,
                brushingReminder: state.brushingReminder
            )
            profileManager.updateProfile(updatedProfile)
            onProfileCreated?(updatedProfile)
        } else {
            let profile = Profile(
                name: trimmedName,
                birthday: state.birthday,
                avatarImageData: imageData,
                selectedAlbumIdentifier: state.selectedAlbumIdentifier,
                imageRevealStyle: state.imageRevealStyle,
                tintColor: state.tintColor,
                brushingEvents: [],
                brushingReminder: state.brushingReminder
            )
            profileManager.addProfile(profile)
            onProfileCreated?(profile)
        }

        dismiss()
    }

    func cancelButtonTapped() {
        dismiss()
    }

    func deleteButtonTapped() {
        state.showingDeleteConfirmation = true
    }

    func deleteConfirmed() {
        guard let profile = existingProfile else { return }
        profileManager.deleteProfile(profile)
        dismiss()
        onProfileDeleted?()
    }

    func imageSelected(_ image: UIImage?) {
        avatarImage = image
        state.avatarImageData = image?.jpegData(compressionQuality: 0.8)
    }

    func albumSelected(identifier: String, title: String) {
        state.selectedAlbumIdentifier = identifier
        state.selectedAlbumTitle = title
    }
}
