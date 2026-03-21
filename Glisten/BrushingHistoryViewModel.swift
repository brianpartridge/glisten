//
//  BrushingHistoryViewModel.swift
//  Glisten
//

import Foundation

@MainActor @Observable
final class BrushingHistoryViewModel {
    var state = BrushingHistoryView.ViewState()
    var groupedEvents: [(String, [BrushingEvent])] = []

    let photoServiceForRows: PhotoService
    let profileManager: ProfileManager
    private let profileId: UUID
    private let onEventsChanged: (() -> Void)?

    init(
        profileManager: ProfileManager,
        profileId: UUID,
        photoService: PhotoService,
        onEventsChanged: (() -> Void)? = nil
    ) {
        self.profileManager = profileManager
        self.profileId = profileId
        self.photoServiceForRows = photoService
        self.onEventsChanged = onEventsChanged
        refreshFromProfile()
    }

    // MARK: - Actions

    func viewAppeared() {
        state.shouldLoadThumbnails = true
    }

    func photoTapped(identifier: String) {
        state.fullscreenPhotoIdentifier = identifier
    }

    func fullscreenPhotoDismissed() {
        state.fullscreenPhotoIdentifier = nil
    }

    func editButtonTapped() {
        state.activeSheet = .parentalGate
    }

    func parentalGateSucceeded() {
        state.isEditing = true
    }

    func doneEditingTapped() {
        state.isEditing = false
    }

    func addEventTapped() {
        state.activeSheet = .editEvent(nil)
    }

    func eventTapped(_ event: BrushingEvent) {
        state.activeSheet = .editEvent(event)
    }

    func deleteEvent(_ event: BrushingEvent) {
        guard var profile = profileManager.getProfile(by: profileId) else { return }
        profile.brushingEvents.removeAll { $0.id == event.id }
        profileManager.updateProfile(profile)
        refreshFromProfile()
        onEventsChanged?()
    }

    func saveEvent(_ event: BrushingEvent, replacing originalId: UUID?) {
        guard var profile = profileManager.getProfile(by: profileId) else { return }
        if let originalId, let index = profile.brushingEvents.firstIndex(where: { $0.id == originalId }) {
            profile.brushingEvents[index] = event
        } else {
            profile.brushingEvents.append(event)
        }
        profileManager.updateProfile(profile)
        refreshFromProfile()
        onEventsChanged?()
    }

    // MARK: - Private

    private func refreshFromProfile() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        state.totalCount = profile.brushingEvents.count
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.longestStreak = StreakCalculations.longestStreak(from: profile.brushingEvents)
        state.hasEvents = !profile.brushingEvents.isEmpty
        groupedEvents = EventGrouping.groupedByMonth(profile.brushingEvents)
    }
}
