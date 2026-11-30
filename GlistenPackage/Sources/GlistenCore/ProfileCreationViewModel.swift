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
        /// The profile has an album identifier, but no album on this device has it. This is
        /// normal after iCloud sync from another device. The identifier is kept.
        public var albumNotOnThisDevice: Bool = false
        public var imageRevealStyle: ImageRevealStyle = .bubbles
        public var tintColor: ProfileColor = .blue
        public var isEditMode: Bool = false
        public var activeSheet: ActiveSheet?
        public var showingDeleteConfirmation: Bool = false
        public var brushingReminder: BrushingReminder = .default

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
    private let albumAvailabilityProvider: ((String) -> AlbumAvailability)?
    private let notificationScheduler: any NotificationScheduler

    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar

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
        albumAvailabilityProvider: ((String) -> AlbumAvailability)? = nil,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler()
    ) {
        self.profileManager = profileManager
        self.existingProfile = existingProfile
        self.dismiss = dismiss
        self.onProfileCreated = onProfileCreated
        self.onProfileDeleted = onProfileDeleted
        self.albumTitleProvider = albumTitleProvider
        self.albumAvailabilityProvider = albumAvailabilityProvider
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
            state.isEditMode = true
            avatarImageData = profile.avatarImageData

            if let albumId = profile.selectedAlbumIdentifier, let albumTitleProvider {
                state.selectedAlbumTitle = albumTitleProvider(albumId)
                // No title can also mean no photo access. Say "not found" only when the
                // availability check agrees, or when there is no check.
                let availability = albumAvailabilityProvider?(albumId) ?? .notFound
                state.albumNotOnThisDevice = state.selectedAlbumTitle == nil && availability == .notFound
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
                brushingReminder: state.brushingReminder
            )
            guard let updatedProfile = profileManager.updateProfile(id: existing.id, with: edit) else {
                dismiss()
                return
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
                brushingReminder: state.brushingReminder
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

    public func imageSelected(_ imageData: Data?) {
        avatarImageData = imageData
        state.avatarImageData = imageData
    }

    public func albumSelected(identifier: String, title: String) {
        state.selectedAlbumIdentifier = identifier
        state.selectedAlbumTitle = title
        state.albumNotOnThisDevice = false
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
