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
    private let profile: Profile

    init(profile: Profile, photoService: PhotoService) {
        self.profile = profile
        self.photoServiceForRows = photoService
        state.totalCount = profile.brushingEvents.count
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.longestStreak = StreakCalculations.longestStreak(from: profile.brushingEvents)
        state.hasEvents = !profile.brushingEvents.isEmpty
        groupedEvents = EventGrouping.groupedByMonth(profile.brushingEvents)
    }

    // MARK: - Actions

    func viewAppeared() {
        state.shouldLoadThumbnails = true
    }

    func photoTapped(identifier: String) {
        state.selectedPhotoIdentifier = identifier
        state.showingFullscreenPhoto = true
    }

    func fullscreenPhotoDismissed() {
        state.showingFullscreenPhoto = false
        state.selectedPhotoIdentifier = nil
    }
}
