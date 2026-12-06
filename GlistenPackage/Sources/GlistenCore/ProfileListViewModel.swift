//
//  ProfileListViewModel.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

@MainActor @Observable
public final class ProfileListViewModel {
    /// One row of the brusher picker.
    public struct Row: Equatable, Sendable, Identifiable {
        public let profile: Profile
        public let currentStreak: Int
        public let brushCount: Int

        public var id: UUID { profile.id }
        /// True when the row shows the streak. Otherwise it shows the brush count.
        public var showsStreak: Bool { currentStreak > 1 }

        public init(profile: Profile, currentStreak: Int, brushCount: Int) {
            self.profile = profile
            self.currentStreak = currentStreak
            self.brushCount = brushCount
        }
    }

    /// The profiles and their events, read in one transaction. The fetch observes both tables,
    /// so a brush or a delete, also one from iCloud sync, updates the rows.
    struct RowsRequest: FetchKeyRequest {
        struct Value: Equatable, Sendable {
            var profiles: [Profile] = []
            var events: [BrushingEvent] = []
        }

        func fetch(_ db: Database) throws -> Value {
            try Value(
                profiles: Profile.inListOrder.fetchAll(db),
                events: BrushingEvent.order { $0.timestamp.desc() }.fetchAll(db)
            )
        }
    }

    public struct ViewState: Equatable, Sendable {
        public enum ActiveSheet: Equatable, Sendable, Identifiable {
            case parentalGate
            case createProfile

            public var id: Self { self }
        }

        public var activeSheet: ActiveSheet?

        public init() {}
    }

    public var state = ViewState()
    public var profileCreationViewModel: ProfileCreationViewModel?
    public let muteWarningViewModel: MuteWarningViewModel

    public let navigationStore: NavigationStore
    private let makePhotoService: @MainActor () -> any PhotoService
    private let albumTitleProvider: ((String) -> String?)?
    private let onUpdateTipParameters: ((Int, Bool) -> Void)?
    private let deviceMuteMonitor: DeviceMuteMonitor
    private let notificationScheduler: any NotificationScheduler
    private let brushingActivityServices: BrushingActivityServices
    @ObservationIgnored @Fetch(RowsRequest()) var rowsData = RowsRequest.Value()
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.refreshSignal) private var refreshSignal
    /// Listens for day and app state changes. It holds the view model weakly and ends at deinit.
    @ObservationIgnored nonisolated(unsafe) private var refreshTask: Task<Void, Never>?
    /// True after the first appearance of the list. The app makes this view model one time, so
    /// the init can run before a profile arrives from iCloud sync.
    @ObservationIgnored private var hasAppeared = false
    /// The "now" of the rows. The init, `viewAppeared()`, and each refresh signal set it. A
    /// database change does not set it. It is observed, so a new day makes the view read the
    /// rows again.
    private var refreshedAt = Date.distantPast

    /// The rows from the last computation, with the fetch value and the day they came from.
    @ObservationIgnored private var rowsCache: (key: RowsKey, rows: [Row])?

    /// The rows of the brusher picker, from the observed fetch.
    ///
    /// The view reads this more than one time for each render, so the rows are cached. They
    /// are computed again only when the fetch value or the day of `refreshedAt` changes. A
    /// streak depends on the day, not on the time of day.
    public var rows: [Row] {
        let now = refreshedAt
        let key = RowsKey(data: rowsData, day: calendar.startOfDay(for: now), calendar: calendar)
        if let rowsCache, rowsCache.key == key {
            return rowsCache.rows
        }
        let rows = Self.rows(profiles: key.data.profiles, events: key.data.events, now: now, calendar: calendar)
        rowsCache = (key, rows)
        return rows
    }

    private struct RowsKey: Equatable {
        let data: RowsRequest.Value
        let day: Date
        let calendar: Calendar
    }

    /// The profiles for navigation, the selection, and the pager. The fetch observes the
    /// profiles table, also changes from iCloud sync. A value arrives after the commit, so after
    /// the create sheet saves a profile, `profileCreated` loads the fetch again before it selects
    /// the profile. The pager then has a page for it.
    @ObservationIgnored @FetchAll(Profile.inListOrder) public var profiles: [Profile]
    @ObservationIgnored @Dependency(\.glistenLog) private var log

    public init(
        navigationStore: NavigationStore,
        makePhotoService: @MainActor @escaping () -> any PhotoService,
        albumTitleProvider: ((String) -> String?)? = nil,
        onUpdateTipParameters: ((Int, Bool) -> Void)? = nil,
        deviceMuteMonitor: DeviceMuteMonitor = DeviceMuteMonitor(),
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler(),
        brushingActivityServices: BrushingActivityServices = BrushingActivityServices()
    ) {
        self.navigationStore = navigationStore
        self.makePhotoService = makePhotoService
        self.albumTitleProvider = albumTitleProvider
        self.onUpdateTipParameters = onUpdateTipParameters
        self.deviceMuteMonitor = deviceMuteMonitor
        self.muteWarningViewModel = MuteWarningViewModel(deviceMuteMonitor: deviceMuteMonitor)
        self.notificationScheduler = notificationScheduler
        self.brushingActivityServices = brushingActivityServices
        refreshedAt = now
        autoSelectSingleProfile()
    }

    deinit {
        refreshTask?.cancel()
    }

    // MARK: - Actions

    /// Sets the "now" of the rows and starts one listener for day and app state changes. A
    /// signal after midnight moves the streaks and counts to the new day.
    public func viewAppeared() {
        refreshedAt = now
        startRefreshListener()
    }

    /// Runs one time, when the list shows for the first time. The app makes this view model
    /// before onboarding ends, so one profile can arrive from iCloud sync after the init. This
    /// loads the profiles, then selects the only profile. A selection from a deep link stays.
    /// A failed load is logged, and nothing is selected.
    public func firstAppearance() async {
        guard !hasAppeared else { return }
        hasAppeared = true
        let loaded: Void? = await log.withErrorLogging(.database, "The profile load at the first appearance failed.") {
            try await $profiles.load()
        }
        guard loaded != nil, navigationStore.selectedProfileId == nil else { return }
        autoSelectSingleProfile()
    }

    public func addProfileButtonTapped() {
        state.activeSheet = .createProfile
        profileCreationViewModel = ProfileCreationViewModel(
            dismiss: { [weak self] in
                self?.dismissCreationSheet()
            },
            onProfileCreated: { [weak self] profile in
                await self?.profileCreated(profile)
            },
            albumTitleProvider: albumTitleProvider,
            photoService: makePhotoService(),
            notificationScheduler: notificationScheduler
        )
    }

    /// A tap on a picker row. The rows and `profiles` come from two fetches, so a row of a
    /// deleted profile can show for a moment. A tap on it does nothing, because the pager would
    /// have no page for it.
    public func rowTapped(_ row: Row) {
        navigateToProfile(id: row.profile.id)
    }

    public func profileSelected(_ profile: Profile) {
        navigationStore.navigateToProfile(id: profile.id)
    }

    /// Called when the user pages to another profile from the detail screen.
    public func pageSelected(id: UUID) {
        guard navigationStore.selectedProfileId != id,
              profiles.contains(where: { $0.id == id })
        else { return }
        navigationStore.selectedProfileId = id
    }

    public func makeProfileDetailViewModel(for profileId: UUID) -> ProfileDetailViewModel {
        ProfileDetailViewModel(
            profileId: profileId,
            photoService: makePhotoService(),
            onProfileDeleted: { [weak self] in
                self?.navigationStore.clearNavigation()
            },
            onUpdateTipParameters: onUpdateTipParameters,
            deviceMuteMonitor: deviceMuteMonitor,
            albumTitleProvider: albumTitleProvider,
            notificationScheduler: notificationScheduler,
            brushingActivityServices: brushingActivityServices
        )
    }

    /// Builds one row for each profile, in the order of `profiles`. `events` can hold the
    /// events of all profiles.
    nonisolated static func rows(
        profiles: [Profile],
        events: [BrushingEvent],
        now: Date,
        calendar: Calendar
    ) -> [Row] {
        let eventsByProfile = Dictionary(grouping: events, by: \.profileID)
        return profiles.map { profile in
            let profileEvents = eventsByProfile[profile.id] ?? []
            return Row(
                profile: profile,
                currentStreak: StreakCalculations.currentStreak(
                    from: profileEvents,
                    referenceDate: now,
                    calendar: calendar
                ),
                brushCount: profileEvents.count
            )
        }
    }

    public func navigateToProfile(id: UUID) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        profileSelected(profile)
    }

    public func checkOnboardingCreate() {
        if navigationStore.shouldShowOnboardingCreate {
            navigationStore.shouldShowOnboardingCreate = false
            addProfileButtonTapped()
        }
    }

    // MARK: - Private

    private func startRefreshListener() {
        guard refreshTask == nil else { return }
        let signals = refreshSignal.signals()
        refreshTask = Task { [weak self] in
            for await _ in signals {
                guard let self else { return }
                self.refreshedAt = self.now
            }
        }
    }

    private func dismissCreationSheet() {
        state.activeSheet = nil
        profileCreationViewModel = nil
    }

    private func autoSelectSingleProfile() {
        if profiles.count == 1, let profile = profiles.first {
            profileSelected(profile)
        }
    }

    /// Loads the profiles again, so the pager has a page for the new profile, then selects it.
    /// A failed load is logged, and the profile is not selected.
    private func profileCreated(_ profile: Profile) async {
        let loaded: Void? = await log.withErrorLogging(.database, "The profile load after a create failed.") {
            try await $profiles.load()
        }
        guard loaded != nil else { return }
        navigateToProfile(id: profile.id)
    }
}
