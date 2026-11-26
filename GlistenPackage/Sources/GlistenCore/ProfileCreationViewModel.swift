//
//  ProfileCreationViewModel.swift
//  Glisten
//

import Dependencies
import Foundation
import SwiftUI

@MainActor @Observable
public final class ProfileCreationViewModel: Identifiable {
    public struct ViewState: Equatable, Sendable {
        public enum ActiveSheet: Equatable, Sendable, Identifiable {
            case imagePicker
            case albumPicker
            case colorPicker

            public var id: Self { self }
        }

        public var name: String = ""
        public var birthdayMonth: Int = 1
        public var birthdayDay: Int = 1
        public var avatarImageData: Data?
        public var selectedAlbumIdentifier: String?
        public var selectedAlbumTitle: String?
        public var imageRevealStyle: ImageRevealStyle = .bubbles
        public var tintColor: ProfileColor = .blue
        public var isEditMode: Bool = false
        public var activeSheet: ActiveSheet?
        public var showingDeleteConfirmation: Bool = false
        public var brushingReminder: BrushingReminder = .default
        /// Experimental: reveal a generated image in place of the album photo.
        public var usesGeneratedImages: Bool = false
        #if DEBUG_MENU
        /// The result of the debug button that clears the cached generated images.
        public var generatedImageCacheMessage: String?
        #endif
        public var generatedImageStyle: GeneratedImageStyle = .animation

        public init() {}
    }

    public let id = UUID()
    public var state = ViewState()
    public var avatarImageData: Data?

    private let profileManager: ProfileManager
    private let existingProfile: Profile?
    private let dismiss: () -> Void
    private let onProfileCreated: ((Profile) -> Void)?
    private let onProfileDeleted: (() -> Void)?
    private let albumTitleProvider: ((String) -> String?)?
    private let notificationScheduler: any NotificationScheduler

    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.preparedImageStore) private var preparedImageStore

    public var canSave: Bool {
        !state.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && avatarImageData != nil
    }

    public init(
        profileManager: ProfileManager,
        existingProfile: Profile? = nil,
        dismiss: @escaping () -> Void,
        onProfileCreated: ((Profile) -> Void)? = nil,
        onProfileDeleted: (() -> Void)? = nil,
        albumTitleProvider: ((String) -> String?)? = nil,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler()
    ) {
        self.profileManager = profileManager
        self.existingProfile = existingProfile
        self.dismiss = dismiss
        self.onProfileCreated = onProfileCreated
        self.onProfileDeleted = onProfileDeleted
        self.albumTitleProvider = albumTitleProvider
        self.notificationScheduler = notificationScheduler

        if let profile = existingProfile {
            state.name = profile.name
            let comps = calendar.dateComponents([.month, .day], from: profile.birthday)
            state.birthdayMonth = comps.month ?? 1
            state.birthdayDay = comps.day ?? 1
            state.avatarImageData = profile.avatarImageData
            state.selectedAlbumIdentifier = profile.selectedAlbumIdentifier
            state.imageRevealStyle = profile.imageRevealStyle
            state.tintColor = profile.tintColor
            state.brushingReminder = profile.brushingReminder
            state.usesGeneratedImages = profile.usesGeneratedImages
            state.generatedImageStyle = profile.generatedImageStyle
            state.isEditMode = true
            avatarImageData = profile.avatarImageData

            if let albumId = profile.selectedAlbumIdentifier {
                state.selectedAlbumTitle = albumTitleProvider?(albumId)
            }
        }
    }

    // MARK: - Actions

    public func saveButtonTapped() {
        let trimmedName = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let imageData = avatarImageData
        let birthday = birthdayDate()

        if let existing = existingProfile {
            let edit = ProfileEdit(
                name: trimmedName,
                birthday: birthday,
                avatarImageData: imageData,
                selectedAlbumIdentifier: state.selectedAlbumIdentifier,
                imageRevealStyle: state.imageRevealStyle,
                tintColor: state.tintColor,
                brushingReminder: state.brushingReminder,
                usesGeneratedImages: state.usesGeneratedImages,
                generatedImageStyle: state.generatedImageStyle
            )
            guard let updatedProfile = profileManager.updateProfile(id: existing.id, with: edit) else {
                dismiss()
                return
            }
            if !edit.usesGeneratedImages || edit.generatedImageStyle != existing.generatedImageStyle {
                preparedImageStore.removeAll(existing.id)
            }
            onProfileCreated?(updatedProfile)
        } else {
            let profile = Profile(
                name: trimmedName,
                birthday: birthday,
                avatarImageData: imageData,
                selectedAlbumIdentifier: state.selectedAlbumIdentifier,
                imageRevealStyle: state.imageRevealStyle,
                tintColor: state.tintColor,
                brushingReminder: state.brushingReminder,
                usesGeneratedImages: state.usesGeneratedImages,
                generatedImageStyle: state.generatedImageStyle
            )
            profileManager.addProfile(profile)
            onProfileCreated?(profile)
        }

        scheduleNotificationsIfNeeded()
        dismiss()
    }

    public func cancelButtonTapped() {
        dismiss()
    }

    public func deleteButtonTapped() {
        state.showingDeleteConfirmation = true
    }

    public func deleteConfirmed() {
        guard let profile = existingProfile else { return }
        notificationScheduler.removeNotifications(for: profile.id)
        profileManager.deleteProfile(profile)
        dismiss()
        onProfileDeleted?()
    }

    #if DEBUG_MENU
    /// Debug menu builds only. Removes all cached generated images of the profile.
    public func clearGeneratedImagesButtonTapped() async {
        guard let profile = existingProfile else { return }
        let store = preparedImageStore
        let count = await Task.detached {
            let count = store.load(profile.id).count
            store.removeAll(profile.id)
            return count
        }.value
        state.generatedImageCacheMessage = count == 1
            ? "Removed 1 generated image."
            : "Removed \(count) generated images."
    }
    #endif

    public func imageSelected(_ imageData: Data?) {
        avatarImageData = imageData
        state.avatarImageData = imageData
    }

    public func albumSelected(identifier: String, title: String) {
        state.selectedAlbumIdentifier = identifier
        state.selectedAlbumTitle = title
    }

    // MARK: - Birthday

    private func birthdayDate() -> Date {
        // Store as a Date with a fixed year for backward compatibility.
        // BirthdayCheck only compares month and day.
        var comps = DateComponents()
        comps.year = 2000
        comps.month = state.birthdayMonth
        comps.day = state.birthdayDay
        return calendar.date(from: comps) ?? now
    }

    // MARK: - Notifications

    private func scheduleNotificationsIfNeeded() {
        let reminder = state.brushingReminder
        guard reminder.morningEnabled || reminder.eveningEnabled else { return }
        Task {
            let granted = await notificationScheduler.requestPermissionIfNeeded()
            if granted {
                notificationScheduler.rescheduleAll(profiles: profileManager.profiles, events: profileManager.allEvents())
            }
        }
    }

    // MARK: - Reminder Time Bindings

    public var morningTimeBinding: Binding<Date> {
        Binding(
            get: {
                NotificationCalculations.timeOfDay(
                    hour: self.state.brushingReminder.morningHour,
                    minute: self.state.brushingReminder.morningMinute,
                    referenceDate: self.now,
                    calendar: self.calendar
                )
            },
            set: { newDate in
                let comps = NotificationCalculations.components(from: newDate, calendar: self.calendar)
                self.state.brushingReminder.morningHour = comps.hour
                self.state.brushingReminder.morningMinute = comps.minute
            }
        )
    }

    public var eveningTimeBinding: Binding<Date> {
        Binding(
            get: {
                NotificationCalculations.timeOfDay(
                    hour: self.state.brushingReminder.eveningHour,
                    minute: self.state.brushingReminder.eveningMinute,
                    referenceDate: self.now,
                    calendar: self.calendar
                )
            },
            set: { newDate in
                let comps = NotificationCalculations.components(from: newDate, calendar: self.calendar)
                self.state.brushingReminder.eveningHour = comps.hour
                self.state.brushingReminder.eveningMinute = comps.minute
            }
        )
    }
}
