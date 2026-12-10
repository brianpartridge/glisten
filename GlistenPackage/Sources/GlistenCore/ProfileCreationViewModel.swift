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
        /// True from a tap on Save until the save ends. A second tap does nothing.
        public var isSaving: Bool = false

        public init() {}
    }

    public let id = UUID()
    public var state = ViewState()
    public var avatarImageData: Data?

    private let existingProfile: Profile?
    private let dismiss: () -> Void
    private let onProfileCreated: ((Profile) async -> Void)?
    private let onProfileDeleted: (() -> Void)?
    private let albumTitleProvider: ((String) -> String?)?
    private let albumAvailabilityProvider: ((String) -> AlbumAvailability)?
    /// Resolves the album entries and makes a new entry with its cloud identifier (issue #96).
    /// With no service, a save writes no album entry.
    private let photoService: (any PhotoService)?
    private let notificationScheduler: any NotificationScheduler
    /// The album that the user picked on this screen, or `nil`. Only a picked album writes a new
    /// album entry.
    private var pickedAlbumIdentifier: String?

    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    @ObservationIgnored @Dependency(\.glistenLog) private var log

    public var canSave: Bool {
        !state.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && avatarImageData != nil
    }

    public init(
        existingProfile: Profile? = nil,
        dismiss: @escaping () -> Void,
        onProfileCreated: ((Profile) async -> Void)? = nil,
        onProfileDeleted: (() -> Void)? = nil,
        albumTitleProvider: ((String) -> String?)? = nil,
        albumAvailabilityProvider: ((String) -> AlbumAvailability)? = nil,
        photoService: (any PhotoService)? = nil,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler()
    ) {
        self.existingProfile = existingProfile
        self.dismiss = dismiss
        self.onProfileCreated = onProfileCreated
        self.onProfileDeleted = onProfileDeleted
        self.albumTitleProvider = albumTitleProvider
        self.albumAvailabilityProvider = albumAvailabilityProvider
        self.photoService = photoService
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

    /// Shows the title of the album of the profile on this device. The album entries can name
    /// an album that the old album column does not, for example after a choice on another device
    /// with iCloud Photos on (issue #96). It does not change `selectedAlbumIdentifier`, so a save
    /// with no picked album keeps the column that older app versions read. A picked album is
    /// not changed.
    public func viewAppeared() async {
        guard let existing = existingProfile, let photoService else { return }
        let profileID = existing.id
        let selections = await log.withErrorLogging(.database, "The album entry read failed. Uses the album column.") {
            try await database.read { db in try ProfileAlbumSelection.forProfile(profileID).fetchAll(db) }
        } ?? []
        let resolution = await AlbumResolver.resolve(
            selections: selections,
            legacyIdentifier: existing.selectedAlbumIdentifier,
            photoService: photoService
        )
        guard pickedAlbumIdentifier == nil else { return }
        switch resolution {
        case .resolved(let localIdentifier, _):
            state.selectedAlbumTitle = photoService.getAlbumTitle(for: localIdentifier)
            state.albumNotOnThisDevice = false
        case .notFound:
            state.selectedAlbumTitle = nil
            state.albumNotOnThisDevice = true
        case .none, .noAccess:
            state.albumNotOnThisDevice = false
        }
    }

    /// Saves the profile. When the user picked an album, it first asks Photos for the cloud
    /// identifier of the album and for the entries that resolve on this device. Then it writes
    /// the profile and the new album entry in one write transaction.
    ///
    /// After a good write it calls `onProfileCreated` with the stored profile. When a reminder
    /// is on, it starts a task that asks for notification permission and then reschedules all
    /// reminders. Then it closes the form. A failed write is logged. An edit of a deleted
    /// profile writes nothing and closes the form.
    public func saveButtonTapped() async {
        guard !state.isSaving else { return }
        state.isSaving = true
        defer { state.isSaving = false }

        // The form values before the Photos calls. The view turns off the form while
        // `isSaving` is true, and the save writes only these values.
        let form = state
        let trimmedName = form.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let imageData = avatarImageData
        let birthday = birthdayDate()
        let albumSelection = await makeAlbumSelectionChange(albumIdentifier: pickedAlbumIdentifier)

        if let existing = existingProfile {
            let edit = ProfileEdit(
                name: trimmedName,
                birthday: birthday,
                avatarImageData: imageData,
                selectedAlbumIdentifier: form.selectedAlbumIdentifier,
                imageRevealStyle: form.imageRevealStyle,
                tintColor: form.tintColor,
                brushingReminder: form.brushingReminder,
                albumSelection: albumSelection
            )
            let updated = database.write(logging: log, "The profile update failed.") { db in
                try ProfileWrites.update(id: existing.id, with: edit, in: db)
            }
            // nil when the write failed or the profile was deleted. A deleted profile is not
            // created again.
            guard let updatedProfile = updated ?? nil else {
                dismiss()
                return
            }
            await onProfileCreated?(updatedProfile)
        } else {
            let draft = Profile.Draft(
                name: trimmedName,
                birthday: birthday,
                avatarImageData: imageData,
                selectedAlbumIdentifier: form.selectedAlbumIdentifier,
                imageRevealStyle: form.imageRevealStyle,
                tintColor: form.tintColor,
                brushingReminder: form.brushingReminder
            )
            let inserted = database.write(logging: log, "The profile insert failed.") { db in
                try ProfileWrites.insert(draft, albumSelection: albumSelection, in: db)
            }
            if let inserted {
                await onProfileCreated?(inserted)
            }
        }

        scheduleNotificationsIfNeeded()
        dismiss()
    }

    /// Does nothing while a save runs, so the save cannot write after the form closes.
    public func cancelButtonTapped() {
        guard !state.isSaving else { return }
        dismiss()
    }

    public func deleteButtonTapped() {
        state.showingDeleteConfirmation = true
    }

    /// Removes the reminders of the profile, deletes the profile and all its rows in one write
    /// transaction, closes the form, and calls `onProfileDeleted`. A failed delete is logged.
    public func deleteConfirmed() {
        guard let profile = existingProfile else { return }
        notificationScheduler.removeNotifications(for: profile.id)
        database.write(logging: log, "The profile delete failed.") { db in
            try ProfileWrites.delete(profile.id, in: db)
        }
        dismiss()
        onProfileDeleted?()
    }

    public func imageSelected(_ imageData: Data?) {
        avatarImageData = imageData
        state.avatarImageData = imageData
    }

    /// Does nothing while a save runs, so the album entry and the album column stay the same.
    public func albumSelected(identifier: String, title: String) {
        guard !state.isSaving else { return }
        pickedAlbumIdentifier = identifier
        state.selectedAlbumIdentifier = identifier
        state.selectedAlbumTitle = title
        state.albumNotOnThisDevice = false
    }

    // MARK: - Album

    /// The new album entry for a picked album, or `nil` when no album was picked or there is no
    /// photo service.
    private func makeAlbumSelectionChange(albumIdentifier: String?) async -> AlbumSelectionChange? {
        guard let albumIdentifier, let photoService else { return nil }
        var existingSelections: [ProfileAlbumSelection] = []
        if let profileID = existingProfile?.id {
            existingSelections = await log.withErrorLogging(
                .database,
                "The album entry read failed. The save replaces no album entry."
            ) {
                try await database.read { db in try ProfileAlbumSelection.forProfile(profileID).fetchAll(db) }
            } ?? []
        }
        return await AlbumSelectionChange.make(
            albumIdentifier: albumIdentifier,
            existingSelections: existingSelections,
            photoService: photoService,
            now: now
        )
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

    /// Asks for permission, then reschedules all reminders. It reads the profiles one time after
    /// the save, so the list has the saved profile.
    private func scheduleNotificationsIfNeeded() {
        let reminder = state.brushingReminder
        guard reminder.morningEnabled || reminder.eveningEnabled else { return }
        Task {
            let granted = await notificationScheduler.requestPermissionIfNeeded()
            if granted {
                notificationScheduler.rescheduleAll(readingFrom: database, log: log)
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
