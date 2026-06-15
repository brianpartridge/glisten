//
//  BrushingHistoryViewModel.swift
//  Glisten
//

import Foundation

@MainActor @Observable
public final class BrushingHistoryViewModel {
    public struct ViewState: Equatable, Sendable {
        public var totalCount: Int = 0
        public var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        public var longestStreak: Int = 0
        public var hasEvents: Bool = false
        public var shouldLoadThumbnails: Bool = false
        public var fullscreenPhotoIdentifier: String?
        public var isEditing: Bool = false

        public enum ActiveSheet: Equatable, Sendable, Identifiable {
            case parentalGate
            case editEvent(BrushingEvent?)

            public var id: String {
                switch self {
                case .parentalGate: return "parentalGate"
                case .editEvent(let event): return "editEvent-\(event?.id.uuidString ?? "new")"
                }
            }
        }

        public var activeSheet: ActiveSheet?

        public init() {}
    }

    public var state = ViewState()
    public var groupedEvents: [(String, [BrushingEvent])] = []

    public let photoServiceForRows: any PhotoService
    public let profileManager: ProfileManager
    private let profileId: UUID
    private let onEventsChanged: (() -> Void)?

    public init(
        profileManager: ProfileManager,
        profileId: UUID,
        photoService: any PhotoService,
        onEventsChanged: (() -> Void)? = nil
    ) {
        self.profileManager = profileManager
        self.profileId = profileId
        self.photoServiceForRows = photoService
        self.onEventsChanged = onEventsChanged
        refreshFromProfile()
    }

    // MARK: - Actions

    public func viewAppeared() {
        state.shouldLoadThumbnails = true
    }

    public func photoTapped(identifier: String) {
        state.fullscreenPhotoIdentifier = identifier
    }

    public func fullscreenPhotoDismissed() {
        state.fullscreenPhotoIdentifier = nil
    }

    public func editButtonTapped() {
        state.activeSheet = .parentalGate
    }

    public func parentalGateSucceeded() {
        state.isEditing = true
    }

    public func doneEditingTapped() {
        state.isEditing = false
    }

    public func addEventTapped() {
        state.activeSheet = .editEvent(nil)
    }

    public func eventTapped(_ event: BrushingEvent) {
        state.activeSheet = .editEvent(event)
    }

    public func deleteEvent(_ event: BrushingEvent) {
        guard var profile = profileManager.getProfile(by: profileId) else { return }
        profile.brushingEvents.removeAll { $0.id == event.id }
        profileManager.updateProfile(profile)
        refreshFromProfile()
        onEventsChanged?()
    }

    public func saveEvent(_ event: BrushingEvent, replacing originalId: UUID?) {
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
