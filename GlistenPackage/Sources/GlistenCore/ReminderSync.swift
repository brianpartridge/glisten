//
//  ReminderSync.swift
//  Glisten
//

import Foundation

/// Reschedules the reminder notifications when a reminder setting changes, also a change that
/// iCloud sync brings from another device.
///
/// It compares the profile ids, names, and reminders after each database change. A brushing
/// event or a ledger change does not reschedule. `rescheduleAll` removes all pending reminders
/// first, so a deleted profile loses its reminders.
@MainActor
public final class ReminderSync {
    struct Fingerprint: Equatable {
        struct Entry: Equatable {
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
    private var fingerprint: Fingerprint
    nonisolated(unsafe) private var task: Task<Void, Never>?

    public init(profileManager: ProfileManager, notificationScheduler: any NotificationScheduler) {
        self.profileManager = profileManager
        self.notificationScheduler = notificationScheduler
        self.fingerprint = Fingerprint(profileManager.profiles)
    }

    deinit {
        task?.cancel()
    }

    /// Starts to listen for database changes. A second call does nothing.
    public func start() {
        guard task == nil else { return }
        fingerprint = Fingerprint(profileManager.profiles)
        let changes = profileManager.changes()
        task = Task { [weak self] in
            for await _ in changes {
                guard let self else { return }
                self.databaseChanged()
            }
        }
    }

    private func databaseChanged() {
        let current = Fingerprint(profileManager.profiles)
        guard current != fingerprint else { return }
        fingerprint = current
        notificationScheduler.rescheduleAll(profiles: profileManager.profiles, events: profileManager.allEvents())
    }
}
