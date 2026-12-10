//
//  BrushingHistoryViewModel.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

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

    /// The screen state. The values that come from the database are computed from the
    /// observed fetch, so they update on each committed change, also a change from iCloud
    /// sync. The other values, for example the sheet, are stored.
    public var state: ViewState {
        get {
            var state = storedState
            summary?.apply(to: &state)
            return state
        }
        set { storedState = newValue }
    }
    /// The events by month, the newest first.
    public var groupedEvents: [(String, [BrushingEvent])] { summary?.groupedEvents ?? [] }

    public let photoServiceForRows: any PhotoService
    /// Counts the photo taps and dismissals. An async photo open publishes only when no newer
    /// tap or dismissal came while Photos mapped its identifier.
    @ObservationIgnored private var photoRequest = 0
    private let profileId: UUID
    private let onEventsChanged: (() -> Void)?
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    @ObservationIgnored @Dependency(\.glistenLog) private var log
    /// The profile and its events. The fetch observes the tables.
    @ObservationIgnored @Fetch var activity: ProfileActivityRequest.Value
    private var storedState = ViewState()
    @ObservationIgnored private var summaryCache: (activity: ProfileActivityRequest.Value, summary: Summary)?

    public init(
        profileId: UUID,
        photoService: any PhotoService,
        onEventsChanged: (() -> Void)? = nil
    ) {
        self.profileId = profileId
        self.photoServiceForRows = photoService
        self.onEventsChanged = onEventsChanged
        _activity = Fetch(wrappedValue: ProfileActivityRequest.Value(), ProfileActivityRequest(profileID: profileId))
    }

    // MARK: - Actions

    public func viewAppeared() {
        state.shouldLoadThumbnails = true
    }

    public func photoTapped(identifier: String) {
        photoRequest += 1
        state.fullscreenPhotoIdentifier = identifier
    }

    /// Opens the photo of an event. The photo can come from another device, so this finds its
    /// local identifier on this device first. When the photo is not on this device, nothing opens.
    public func photoTapped(_ event: BrushingEvent) async {
        photoRequest += 1
        let request = photoRequest
        guard let identifier = await photoServiceForRows.photoIdentifierOnThisDevice(for: event),
              request == photoRequest else { return }
        photoTapped(identifier: identifier)
    }

    public func fullscreenPhotoDismissed() {
        photoRequest += 1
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

    /// Deletes the event in its own write transaction and calls `onEventsChanged`. The ledger
    /// entries of the event stay. A failed delete is logged.
    public func deleteEvent(_ event: BrushingEvent) {
        guard activity.profile != nil else { return }
        database.write(logging: log, "The event delete failed.") { db in
            try EventWrites.delete(event.id, in: db)
        }
        onEventsChanged?()
    }

    /// Sets the time of `existingEvent`, or inserts a new event with no tokens when it is nil.
    /// Then it calls `onEventsChanged`. A failed write is logged.
    public func saveEvent(timestamp: Date, existingEvent: BrushingEvent?) {
        guard activity.profile != nil else { return }
        if let existingEvent {
            database.write(logging: log, "The event update failed.") { db in
                try EventWrites.setTimestamp(timestamp, of: existingEvent.id, in: db)
            }
        } else {
            let newEvent = BrushingEvent.Draft(profileID: profileId, timestamp: timestamp)
            database.write(logging: log, "The event insert failed.") { db in
                try EventWrites.insert(newEvent, in: db)
            }
        }
        onEventsChanged?()
    }

    // MARK: - Private

    /// The summary of the fetched value. When the profile is not in the database, it keeps
    /// the last summary, so a deleted profile keeps its last state.
    private var summary: Summary? {
        let activity = self.activity
        if let summaryCache, summaryCache.activity == activity {
            return summaryCache.summary
        }
        guard let profile = activity.profile else { return summaryCache?.summary }
        let summary = Self.summary(profile: profile, events: activity.events, calendar: calendar)
        summaryCache = (activity, summary)
        return summary
    }
}

// MARK: - Summary

extension BrushingHistoryViewModel {
    /// The state that comes from the database, computed from one fetched value.
    struct Summary: Sendable {
        var totalCount: Int
        var profileTintColorRawValue: String
        var longestStreak: Int
        var hasEvents: Bool
        var groupedEvents: [(String, [BrushingEvent])]

        func apply(to state: inout ViewState) {
            state.totalCount = totalCount
            state.profileTintColorRawValue = profileTintColorRawValue
            state.longestStreak = longestStreak
            state.hasEvents = hasEvents
        }
    }

    /// Computes the history from the fetched profile and its events, the newest first.
    nonisolated static func summary(profile: Profile, events: [BrushingEvent], calendar: Calendar) -> Summary {
        Summary(
            totalCount: events.count,
            profileTintColorRawValue: profile.tintColor.rawValue,
            longestStreak: StreakCalculations.longestStreak(from: events, calendar: calendar),
            hasEvents: !events.isEmpty,
            groupedEvents: EventGrouping.groupedByMonth(events, calendar: calendar)
        )
    }
}
