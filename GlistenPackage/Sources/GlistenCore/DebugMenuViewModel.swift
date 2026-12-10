//
//  DebugMenuViewModel.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set. Package.swift sets it for Debug builds, and
//  ci_scripts/ci_pre_xcodebuild.sh sets it for a Release build when GLISTEN_DEBUG_MENU=YES.
//

#if DEBUG_MENU
import Dependencies
import Foundation
import SQLiteData

// MARK: - Brush duration override

/// The brush duration that the debug menu sets. It is kept across launches in `keyValueStore`.
///
/// Read and write it only in DEBUG_MENU builds. Other builds use
/// `BrushingActivityViewModel.defaultBrushingDuration`.
public struct BrushingDurationOverride: Sendable {
    /// The choices that the debug menu offers, in seconds. `nil` is the default duration.
    public static let options: [TimeInterval?] = [5, 10, 30, nil]

    static let key = "debug.brushingDurationSeconds"

    @Dependency(\.keyValueStore) private var keyValueStore

    public init() {}

    /// The stored duration, or `nil` when the debug menu set none.
    public var value: TimeInterval? {
        let seconds = keyValueStore.integer(forKey: Self.key)
        return seconds > 0 ? TimeInterval(seconds) : nil
    }

    /// Stores the duration. `nil` removes the override, so the brush uses the default duration.
    public func setValue(_ duration: TimeInterval?) {
        if let duration {
            keyValueStore.set(Int(duration.rounded()), forKey: Self.key)
        } else {
            keyValueStore.removeValue(forKey: Self.key)
        }
    }
}

// MARK: - Brush control style override

/// The brushing control style that the debug menu sets. It is kept across launches in `keyValueStore`.
///
/// Read and write it only in DEBUG_MENU builds. Other builds use `.legacy`.
public struct BrushingControlStyleOverride: Sendable {
    static let key = "debug.brushingControlStyle"
    /// The stored integer for `.floating`. `.legacy` is the default, so it removes the key.
    static let floatingValue = 1

    @Dependency(\.keyValueStore) private var keyValueStore

    public init() {}

    /// The stored style, or `.legacy` when the debug menu set none.
    public var value: BrushingControlStyle {
        keyValueStore.integer(forKey: Self.key) == Self.floatingValue ? .floating : .legacy
    }

    /// Stores the style. `.legacy` removes the stored value.
    public func setValue(_ style: BrushingControlStyle) {
        switch style {
        case .legacy:
            keyValueStore.removeValue(forKey: Self.key)
        case .floating:
            keyValueStore.set(Self.floatingValue, forKey: Self.key)
        }
    }
}

// MARK: - Calculations

public enum DebugMenuCalculations {
    /// The app version in the form "v1.0 (1)". A missing value shows as "?".
    public static func versionText(version: String?, build: String?) -> String {
        "v\(version ?? "?") (\(build ?? "?"))"
    }

    /// "5 seconds", "30 seconds", "1 minute", or "2 minutes".
    public static func durationText(_ duration: TimeInterval) -> String {
        let seconds = Int(duration.rounded())
        if seconds >= 60, seconds.isMultiple(of: 60) {
            let minutes = seconds / 60
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        }
        return seconds == 1 ? "1 second" : "\(seconds) seconds"
    }

    /// The short label of a duration choice: "5s", "2m", or "Default" for `nil`.
    public static func durationChoiceText(_ duration: TimeInterval?) -> String {
        guard let duration else { return "Default" }
        let seconds = Int(duration.rounded())
        if seconds >= 60, seconds.isMultiple(of: 60) {
            return "\(seconds / 60)m"
        }
        return "\(seconds)s"
    }
}

// MARK: - ViewModel

@MainActor @Observable
public final class DebugMenuViewModel {
    public struct ViewState: Equatable, Sendable {
        public enum ActiveSheet: Equatable, Sendable, Identifiable {
            case transfer

            public var id: Self { self }
        }

        @Selection public struct ProfileRow: Equatable, Sendable, Identifiable {
            public let id: UUID
            public let name: String
        }

        public var versionText: String = ""
        /// The stored override. `nil` means the brush uses `defaultBrushingDuration`.
        public var brushingDuration: TimeInterval?
        public var brushingDurationOptions: [TimeInterval?] = BrushingDurationOverride.options
        public var defaultBrushingDuration: TimeInterval = 0
        public var brushingControlStyle: BrushingControlStyle = .legacy
        public var brushingControlStyleOptions: [BrushingControlStyle] = BrushingControlStyle.allCases
        public var statusMessage: String?
        public var activeSheet: ActiveSheet?
        /// The iCloud sync facts: account, engine, last sync, errors. Empty with no controller.
        public var syncRows: [SyncRow] = []
        public var isSyncNowEnabled: Bool = false
        public var isSyncing: Bool = false

        public struct SyncRow: Equatable, Sendable, Identifiable {
            public let label: String
            public let value: String
            public var id: String { label }
        }

        public init() {}
    }

    public var state = ViewState()
    public var profileTransferViewModel: ProfileTransferViewModel?

    private let navigationStore: NavigationStore
    private let notificationScheduler: any NotificationScheduler
    private let dismiss: () -> Void
    private let appVersion: String?
    private let buildNumber: String?
    private let transferWorkDirectory: URL
    private let safetyBackupDirectory: URL
    private let syncController: SyncController?
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    @ObservationIgnored @Dependency(\.glistenLog) private var log
    /// The profiles that the duplicate and notification rows show. The fetch observes the
    /// table, so a profile from iCloud sync or an import shows at once.
    @ObservationIgnored @FetchAll(
        Profile.select { ViewState.ProfileRow.Columns(id: $0.id, name: $0.name) }
    ) public var profiles
    @ObservationIgnored nonisolated(unsafe) private var syncStatusTask: Task<Void, Never>?
    @ObservationIgnored private let brushingDurationOverride = BrushingDurationOverride()
    @ObservationIgnored private let brushingControlStyleOverride = BrushingControlStyleOverride()

    public init(
        navigationStore: NavigationStore,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler(),
        appVersion: String?,
        buildNumber: String?,
        transferWorkDirectory: URL = ProfileTransferViewModel.defaultWorkDirectory,
        safetyBackupDirectory: URL = ProfileTransferViewModel.defaultSafetyBackupDirectory,
        syncController: SyncController? = nil,
        dismiss: @escaping () -> Void
    ) {
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.transferWorkDirectory = transferWorkDirectory
        self.safetyBackupDirectory = safetyBackupDirectory
        self.navigationStore = navigationStore
        self.notificationScheduler = notificationScheduler
        self.syncController = syncController
        self.dismiss = dismiss
        state.versionText = DebugMenuCalculations.versionText(version: appVersion, build: buildNumber)
        state.brushingDuration = brushingDurationOverride.value
        state.defaultBrushingDuration = BrushingActivityViewModel.defaultBrushingDuration
        state.brushingControlStyle = brushingControlStyleOverride.value
        refreshSyncStatus()
        if let syncController {
            syncStatusTask = Task { [weak self] in
                for await _ in Observations({ Self.syncSnapshot(syncController) }) {
                    guard let self else { return }
                    self.refreshSyncStatus()
                }
            }
        }
    }

    deinit {
        syncStatusTask?.cancel()
    }

    /// The controller values that the sync rows show. A change to one updates the rows.
    private struct SyncSnapshot: Equatable, Sendable {
        var hasEngine: Bool
        var isRunning: Bool
        var isSynchronizing: Bool
        var lastSyncEnded: Date?
        var startError: String?
        var lastAccountChange: SyncController.AccountChange?
        var accountStatus: String?
    }

    private static func syncSnapshot(_ controller: SyncController) -> SyncSnapshot {
        SyncSnapshot(
            hasEngine: controller.engine != nil,
            isRunning: controller.isRunning,
            isSynchronizing: controller.isSynchronizing,
            lastSyncEnded: controller.lastSyncEnded,
            startError: controller.startError,
            lastAccountChange: controller.lastAccountChange,
            accountStatus: controller.accountStatus
        )
    }

    // MARK: - Sync

    /// Reads the iCloud account status again, then updates the sync lines. It writes nothing.
    public func viewAppeared() async {
        await syncController?.refreshAccountStatus()
        refreshSyncStatus()
    }

    /// Sends the local changes and fetches the remote changes with `SyncController.syncNow()`.
    /// The status message shows the result. It does nothing when there is no sync controller.
    public func syncNowButtonTapped() async {
        guard let syncController else { return }
        state.isSyncing = true
        do {
            try await syncController.syncNow()
            state.statusMessage = "Sync finished."
        } catch {
            state.statusMessage = "Sync failed: \(error.localizedDescription)"
        }
        state.isSyncing = false
        refreshSyncStatus()
    }

    private func refreshSyncStatus() {
        guard let syncController else {
            state.syncRows = []
            state.isSyncNowEnabled = false
            return
        }
        typealias Row = ViewState.SyncRow
        var rows = [
            Row(label: "Account", value: syncController.accountStatus ?? "Checking"),
            Row(label: "Engine", value: !syncController.isRunning
                ? "Not Running"
                : (syncController.isSynchronizing ? "Running, Syncing" : "Running")),
            Row(label: "Last Sync End", value: syncController.lastSyncEnded.map(formattedDate) ?? "None")
        ]
        if let startError = syncController.startError {
            rows.append(Row(label: "Start Error", value: startError))
        }
        if let change = syncController.lastAccountChange {
            var value = "\(change.kind.rawValue), \(formattedDate(change.date))"
            if let backup = change.backupURL {
                value += ", backup \(backup.lastPathComponent)"
            }
            if let error = change.backupError {
                value += ", backup failed: \(error)"
            }
            switch change.resolution {
            case .keptLocalData: value += ", kept local data"
            case .removedLocalData: value += ", removed local data"
            case .removeFailed(let error): value += ", remove failed: \(error)"
            case nil: break
            }
            rows.append(Row(label: "Last Account Change", value: value))
        }
        state.syncRows = rows
        state.isSyncNowEnabled = syncController.isRunning
    }

    /// For example "Nov 10, 2026 at 10:40 AM", in the calendar's time zone and locale.
    private func formattedDate(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? Locale(identifier: "en_US_POSIX")
        return date.formatted(style)
    }

    // MARK: - Actions

    /// Stores the brush duration in the key-value store, or removes it for nil. The next brush
    /// uses it.
    public func brushingDurationSelected(_ duration: TimeInterval?) {
        brushingDurationOverride.setValue(duration)
        state.brushingDuration = duration
    }

    /// Stores the brush control style in the key-value store. `.legacy` removes the stored
    /// value. The next brush uses it.
    public func brushingControlStyleSelected(_ style: BrushingControlStyle) {
        brushingControlStyleOverride.setValue(style)
        state.brushingControlStyle = style
    }

    public func exportImportButtonTapped() {
        var syncBeforeRestore: (@MainActor () async throws -> Void)?
        if let syncController {
            syncBeforeRestore = { try await syncController.syncNow() }
        }
        profileTransferViewModel = ProfileTransferViewModel(
            dismiss: { [weak self] in
                self?.transferSheetDismissed()
            },
            notificationScheduler: notificationScheduler,
            appVersion: appVersion ?? "?",
            appBuild: buildNumber ?? "?",
            workDirectory: transferWorkDirectory,
            safetyBackupDirectory: safetyBackupDirectory,
            syncBeforeRestore: syncBeforeRestore
        )
        state.activeSheet = .transfer
    }

    /// Copies the profile, its album entries, and its brushing events into a new profile named
    /// "<name> COPY".
    /// The profile is read in the write transaction, so the copy has its stored values.
    /// The copy gets no ledger entries and no milestone record. A failed copy is logged, and the
    /// status message says so.
    public func duplicateProfileButtonTapped(id: UUID) {
        guard let row = profiles.first(where: { $0.id == id }) else { return }
        // One transaction, so a failure leaves no copy with only some of its rows.
        let result = database.write(logging: log, "The profile copy failed.") { db -> Profile? in
            guard let profile = try Profile.find(id).fetchOne(db) else { return nil }
            let copy = try ProfileWrites.insert(
                Profile.Draft(
                    name: "\(profile.name) COPY",
                    birthday: profile.birthday,
                    avatarImageData: profile.avatarImageData,
                    selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
                    imageRevealStyle: profile.imageRevealStyle,
                    tintColor: profile.tintColor,
                    brushingReminder: profile.brushingReminder
                ),
                in: db
            )
            try Self.copyRows(of: profile.id, to: copy.id, in: db)
            return copy
        }
        guard let result else {
            state.statusMessage = "The copy of \(row.name) failed."
            return
        }
        // nil when the profile was deleted after its row showed.
        if let copy = result {
            state.statusMessage = "Added \(copy.name)."
        }
    }

    /// Copies the album entries and the brushing events of a profile to its copy. The database
    /// gives each copied row a new id.
    private static func copyRows(of sourceID: Profile.ID, to copyID: Profile.ID, in db: Database) throws {
        for selection in try ProfileAlbumSelection.forProfile(sourceID).fetchAll(db) {
            try ProfileAlbumSelection.insert {
                ProfileAlbumSelection.Draft(
                    profileID: copyID,
                    localIdentifier: selection.localIdentifier,
                    cloudIdentifier: selection.cloudIdentifier,
                    smartAlbumSubtype: selection.smartAlbumSubtype,
                    createdAt: selection.createdAt
                )
            }
            .execute(db)
        }
        for event in try BrushingEvent.forProfile(sourceID).fetchAll(db) {
            try EventWrites.insert(
                BrushingEvent.Draft(
                    profileID: copyID,
                    timestamp: event.timestamp,
                    photoLocalIdentifier: event.photoLocalIdentifier,
                    isStreakKeeper: event.isStreakKeeper,
                    photoCloudIdentifier: event.photoCloudIdentifier
                ),
                in: db
            )
        }
    }

    /// Asks for notification permission, then schedules a notification that fires after 3 seconds.
    public func testNotificationButtonTapped(id: UUID) async {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        let result = await notificationScheduler.scheduleTestNotification(
            profileId: profile.id,
            profileName: profile.name
        )
        switch result {
        case .scheduled:
            state.statusMessage = "A notification for \(profile.name) fires in 3 seconds."
        case .permissionDenied:
            state.statusMessage = "Notifications are not allowed. Turn them on in Settings."
        case .failed(let description):
            state.statusMessage = "The notification for \(profile.name) failed: \(description)"
        }
    }

    public func doneButtonTapped() {
        dismiss()
    }

    /// Runs when the transfer sheet closes, from Done or from a swipe down.
    /// An import can remove the profile that is open, so go back to the profile list.
    ///
    /// The check reads the database one time. The fetch value can be from before the import.
    /// The function stays synchronous, so the sheet state is nil before the view reads it again.
    public func transferSheetDismissed() {
        state.activeSheet = nil
        profileTransferViewModel = nil
        guard let selectedProfileId = navigationStore.selectedProfileId else { return }
        let exists = log.withErrorLogging(.database, "The profile read after a transfer failed.") {
            try database.read { db in try Profile.find(selectedProfileId).fetchCount(db) > 0 }
        }
        if exists == false {
            navigationStore.clearNavigation()
        }
    }
}
#endif
