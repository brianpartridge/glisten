//
//  NotificationScheduler.swift
//  Glisten
//

import Foundation
import Observation
import SQLiteData
import UserNotifications

/// The result of `scheduleTestNotification(profileId:profileName:)`.
public enum TestNotificationResult: Equatable, Sendable {
    case scheduled
    case permissionDenied
    case failed(String)
}

/// The reminder boundary. `RealNotificationScheduler` conforms in the app. Tests and previews
/// use `FakeNotificationScheduler`.
///
/// Each requirement runs on the main actor and never throws. A conformer must not use
/// `UNUserNotificationCenter` outside the app, because it crashes on macOS with no app.
@MainActor
public protocol NotificationScheduler: AnyObject {
    /// Removes all pending reminders, then adds one repeating reminder for each enabled
    /// morning or evening reminder of each profile in `profiles`.
    ///
    /// `profiles` must hold every profile, because a profile that is not in the list loses its
    /// reminders. A reminder is never skipped because of a recent brush. Each reminder carries
    /// the deep link of its profile in `userInfo["url"]`. A failed add is not reported.
    func rescheduleAll(profiles: [Profile])
    /// Removes the pending morning and evening reminders of one profile. It changes no other
    /// profile.
    func removeNotifications(for profileId: UUID)
    /// Asks the user for permission to show alerts, sounds, and badges, but only when the user
    /// did not answer before. So a denial is never asked again. Returns true when reminders can
    /// show, and false after a denial or a failed request.
    func requestPermissionIfNeeded() async -> Bool
    /// Asks for permission, then shows one evening reminder for the profile a few seconds later.
    /// The debug menu uses it to check reminders by hand. Gives `.permissionDenied` with no
    /// permission, and `.failed` with the reason when the add fails.
    func scheduleTestNotification(profileId: UUID, profileName: String) async -> TestNotificationResult
}

extension NotificationScheduler {
    /// Reads the profiles one time, then reschedules all reminders. A caller runs it after its
    /// own write, so the read has that write. A failed read is logged, and nothing changes.
    public func rescheduleAll(readingFrom database: any DatabaseReader, log: GlistenLog) {
        let profiles = log.withErrorLogging(.database, "The profile read for reminders failed.") {
            try database.read { db in try Profile.inListOrder.fetchAll(db) }
        }
        if let profiles {
            rescheduleAll(profiles: profiles)
        }
    }
}

/// Test and preview scheduler. It schedules nothing and records each call.
///
/// It is `@Observable`, so a test can wait on a count with `Observations` and need not poll.
@MainActor @Observable
public final class FakeNotificationScheduler: NotificationScheduler {
    /// The value that `requestPermissionIfNeeded()` returns.
    public var permissionGranted: Bool
    public private(set) var rescheduleAllCallCount = 0
    /// The profile ids of the last `rescheduleAll(profiles:)` call, in order.
    public private(set) var rescheduledProfileIds: [UUID] = []
    public private(set) var removedProfileIds: [UUID] = []
    public private(set) var permissionRequestCount = 0
    public private(set) var testNotifications: [TestNotification] = []
    /// The value that `scheduleTestNotification(profileId:profileName:)` returns.
    public var testNotificationResult: TestNotificationResult = .scheduled

    /// One call to `scheduleTestNotification(profileId:profileName:)`.
    public struct TestNotification: Equatable, Sendable {
        public let profileId: UUID
        public let profileName: String
    }

    public init(permissionGranted: Bool = false) {
        self.permissionGranted = permissionGranted
    }

    public func rescheduleAll(profiles: [Profile]) {
        rescheduleAllCallCount += 1
        rescheduledProfileIds = profiles.map(\.id)
    }

    public func removeNotifications(for profileId: UUID) {
        removedProfileIds.append(profileId)
    }

    public func requestPermissionIfNeeded() async -> Bool {
        permissionRequestCount += 1
        return permissionGranted
    }

    public func scheduleTestNotification(profileId: UUID, profileName: String) async -> TestNotificationResult {
        testNotifications.append(TestNotification(profileId: profileId, profileName: profileName))
        return testNotificationResult
    }
}

@MainActor
public final class RealNotificationScheduler {
    public static let shared = RealNotificationScheduler()

    private let center = UNUserNotificationCenter.current()

    private init() {}

    // MARK: - Permission

    public func requestPermissionIfNeeded() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .authorized, .provisional:
            return true
        default:
            return false
        }
    }

    // MARK: - Scheduling

    /// Replaces all pending reminders with one repeating request per enabled reminder.
    ///
    /// A reminder is always scheduled, because a repeating trigger
    /// that is not added does not come back until the next call.
    public func rescheduleAll(profiles: [Profile]) {
        center.removeAllPendingNotificationRequests()
        for profile in profiles {
            scheduleReminders(for: profile)
        }
    }

    public func removeNotifications(for profileId: UUID) {
        let identifiers = [
            Self.notificationIdentifier(profileId: profileId, period: "morning"),
            Self.notificationIdentifier(profileId: profileId, period: "evening")
        ]
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    public func scheduleTestNotification(profileId: UUID, profileName: String) async -> TestNotificationResult {
        guard await requestPermissionIfNeeded() else { return .permissionDenied }

        let message = NotificationCalculations.randomMessage(for: "evening", profileName: profileName)
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        content.userInfo = Self.notificationUserInfo(profileId: profileId, period: "test")

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        let request = UNNotificationRequest(
            identifier: "glisten.test.\(profileId.uuidString)",
            content: content,
            trigger: trigger
        )
        do {
            try await center.add(request)
            return .scheduled
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    // MARK: - Private

    private func scheduleReminders(for profile: Profile) {
        let reminder = profile.brushingReminder
        if reminder.morningEnabled {
            scheduleRepeating(
                profileId: profile.id,
                profileName: profile.name,
                period: "morning",
                hour: reminder.morningHour,
                minute: reminder.morningMinute
            )
        }
        if reminder.eveningEnabled {
            scheduleRepeating(
                profileId: profile.id,
                profileName: profile.name,
                period: "evening",
                hour: reminder.eveningHour,
                minute: reminder.eveningMinute
            )
        }
    }

    private func scheduleRepeating(
        profileId: UUID,
        profileName: String,
        period: String,
        hour: Int,
        minute: Int
    ) {
        let content = UNMutableNotificationContent()
        let message = NotificationCalculations.randomMessage(for: period, profileName: profileName)
        content.title = message.title
        content.body = message.body
        content.sound = .default
        content.userInfo = Self.notificationUserInfo(profileId: profileId, period: period)

        var dateComponents = DateComponents()
        dateComponents.hour = hour
        dateComponents.minute = minute

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(
            identifier: Self.notificationIdentifier(profileId: profileId, period: period),
            content: content,
            trigger: trigger
        )
        center.add(request)
    }

    // MARK: - Identifiers

    public static func notificationIdentifier(profileId: UUID, period: String) -> String {
        NotificationCalculations.notificationIdentifier(profileId: profileId, period: period)
    }

    public static func notificationUserInfo(profileId: UUID, period: String) -> [AnyHashable: Any] {
        [
            "url": DeepLink.profileDetail(identifier: profileId.uuidString).urlString,
            "period": period
        ]
    }
}

extension RealNotificationScheduler: NotificationScheduler {}
