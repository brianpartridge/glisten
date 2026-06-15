//
//  NotificationScheduler.swift
//  Glisten
//

import Foundation
import UserNotifications

@MainActor
public protocol NotificationScheduler: AnyObject {
    func rescheduleAll(profiles: [Profile])
    func removeNotifications(for profileId: UUID)
    func requestPermissionIfNeeded() async -> Bool
}

@MainActor
public final class FakeNotificationScheduler: NotificationScheduler {
    public init() {}
    public func rescheduleAll(profiles: [Profile]) {}
    public func removeNotifications(for profileId: UUID) {}
    public func requestPermissionIfNeeded() async -> Bool { false }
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

    /// Reschedules all notifications for all profiles.
    /// Call after any profile save, delete, or brushing event.
    public func rescheduleAll(profiles: [Profile]) {
        center.removeAllPendingNotificationRequests()

        for profile in profiles {
            scheduleReminders(for: profile)
        }
    }

    /// Removes all notifications for a specific profile.
    public func removeNotifications(for profileId: UUID) {
        let identifiers = [
            Self.notificationIdentifier(profileId: profileId, period: "morning"),
            Self.notificationIdentifier(profileId: profileId, period: "evening"),
        ]
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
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
                minute: reminder.morningMinute,
                events: profile.brushingEvents
            )
        }

        if reminder.eveningEnabled {
            scheduleRepeating(
                profileId: profile.id,
                profileName: profile.name,
                period: "evening",
                hour: reminder.eveningHour,
                minute: reminder.eveningMinute,
                events: profile.brushingEvents
            )
        }
    }

    private func scheduleRepeating(
        profileId: UUID,
        profileName: String,
        period: String,
        hour: Int,
        minute: Int,
        events: [BrushingEvent]
    ) {
        if NotificationCalculations.shouldSuppress(scheduledHour: hour, scheduledMinute: minute, events: events) {
            return
        }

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
        let identifier = Self.notificationIdentifier(profileId: profileId, period: period)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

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
