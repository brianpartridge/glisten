//
//  BrushingHistoryViewModel.swift
//  Glisten
//

import Dependencies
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
    /// Reads the events again after an import replaces all data. It ends at deinit.
    @ObservationIgnored nonisolated(unsafe) private var replacementTask: Task<Void, Never>?
    @ObservationIgnored @Dependency(\.calendar) private var calendar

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
        let replacements = profileManager.dataReplacements()
        replacementTask = Task { [weak self] in
            for await _ in replacements {
                guard let self else { return }
                self.refreshFromProfile()
            }
        }
    }

    deinit {
        replacementTask?.cancel()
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
        guard profileManager.getProfile(by: profileId) != nil else { return }
        profileManager.deleteEvent(event)
        refreshFromProfile()
        onEventsChanged?()
    }

    public func saveEvent(timestamp: Date, existingEvent: BrushingEvent?) {
        guard profileManager.getProfile(by: profileId) != nil else { return }
        if var existing = existingEvent {
            existing.timestamp = timestamp
            profileManager.updateEvent(existing)
        } else {
            let newEvent = BrushingEvent(profileID: profileId, timestamp: timestamp)
            profileManager.addEvent(newEvent)
        }
        refreshFromProfile()
        onEventsChanged?()
    }

    // MARK: - Private

    private func refreshFromProfile() {
        guard let profile = profileManager.getProfile(by: profileId) else { return }
        let profileEvents = profileManager.events(for: profileId)
        state.totalCount = profileEvents.count
        state.profileTintColorRawValue = profile.tintColor.rawValue
        state.longestStreak = StreakCalculations.longestStreak(from: profileEvents, calendar: calendar)
        state.hasEvents = !profileEvents.isEmpty
        groupedEvents = EventGrouping.groupedByMonth(profileEvents, calendar: calendar)
    }
}
