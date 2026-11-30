//
//  ReminderSync.swift
//  Glisten
//

import Foundation
import SQLiteData

/// Reschedules the reminder notifications when a reminder setting changes, also a change that
/// iCloud sync brings from another device.
///
/// It reads the profiles with `@FetchAll` and waits on `Observations` of their ids, names, and
/// reminders. The fetch observes only the profiles table, so a brushing event or a ledger
/// change does not reschedule. `rescheduleAll` removes all pending reminders
/// first, so a deleted profile loses its reminders.
///
/// A profile that comes down by sync skips the create screen, so nothing asked for notification
/// permission. So while the app is in the foreground, a profile with an enabled reminder asks
/// first, and the reschedule runs after the answer. `requestPermissionIfNeeded()` asks only
/// when the permission is not determined, so a denial is never asked again.
@MainActor
public final class ReminderSync {
    struct Fingerprint: Equatable, Sendable {
        struct Entry: Equatable, Sendable {
            let id: UUID
            let name: String
            let reminder: BrushingReminder
        }

        let entries: [Entry]

        init(_ profiles: [Profile]) {
            entries = profiles
                .map { Entry(id: $0.id, name: $0.name, reminder: $0.brushingReminder) }
                .sorted { $0.id.uuidString < $1.id.uuidString }
        }
    }

    private let profileManager: ProfileManager
    private let notificationScheduler: any NotificationScheduler
    /// The profiles, also the ones from iCloud sync. The fetch observes the profiles table.
    @FetchAll private var profiles: [Profile]
    private var fingerprint = Fingerprint([])
    /// True between `appBecameActive()` and `appEnteredBackground()`.
    private(set) var isInForeground = false
    nonisolated(unsafe) private var task: Task<Void, Never>?

    public init(profileManager: ProfileManager, notificationScheduler: any NotificationScheduler) {
        self.profileManager = profileManager
        self.notificationScheduler = notificationScheduler
        fingerprint = Fingerprint(profiles)
    }

    deinit {
        task?.cancel()
    }

    /// Starts to listen for profile changes. A second call does nothing.
    public func start() {
        guard task == nil else { return }
        fingerprint = Fingerprint(profiles)
        let fingerprints = Observations<Fingerprint, Never>.untilFinished { @MainActor [weak self] in
            guard let self else { return .finish }
            return .next(Fingerprint(self.profiles))
        }
        task = Task { [weak self] in
            for await current in fingerprints {
                guard let self else { return }
                await self.profilesChanged(to: current)
            }
        }
    }

    /// Call it each time the app becomes active. It asks for permission when a profile has an
    /// enabled reminder, for example a profile that synced while the app was in the background.
    /// Then it reschedules all reminders.
    public func appBecameActive() async {
        isInForeground = true
        await reschedule(askingForPermission: true)
    }

    /// Call it when the app goes to the background. A change after it asks for no permission
    /// until the app is active again.
    public func appEnteredBackground() {
        isInForeground = false
    }

    private func profilesChanged(to current: Fingerprint) async {
        guard current != fingerprint else { return }
        fingerprint = current
        await reschedule(askingForPermission: isInForeground)
    }

    private func reschedule(askingForPermission: Bool) async {
        let hasEnabledReminder = profiles.contains {
            $0.brushingReminder.morningEnabled || $0.brushingReminder.eveningEnabled
        }
        if askingForPermission && hasEnabledReminder {
            _ = await notificationScheduler.requestPermissionIfNeeded()
        }
        notificationScheduler.rescheduleAll(profiles: profiles, events: profileManager.allEvents())
    }
}
