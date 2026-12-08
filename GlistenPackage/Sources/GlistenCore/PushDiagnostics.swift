//
//  PushDiagnostics.swift
//  Glisten
//

import CloudKit
import Dependencies
import Foundation

/// The facts of one remote notification that are safe to log. It holds no personal data.
public struct RemoteNotificationSummary: Equatable, Sendable {
    /// The CloudKit kind of the notification. Nil when it is not a CloudKit notification.
    public enum CloudKitKind: String, Equatable, Sendable {
        case database = "Database"
        case recordZone = "Record Zone"
        case query = "Query"
        case readNotification = "Read Notification"
        case unknown = "Unknown"
    }

    public var cloudKitKind: CloudKitKind?
    /// The subscription that sent the notification, if CloudKit gives one. The sync engine
    /// makes this id, so it holds no personal data. It is still logged as private.
    public var subscriptionID: String?
    /// True when CloudKit dropped some of the notification data, because it was too large.
    public var isPruned: Bool

    public var isCloudKit: Bool { cloudKitKind != nil }

    public init(cloudKitKind: CloudKitKind?, subscriptionID: String? = nil, isPruned: Bool = false) {
        self.cloudKitKind = cloudKitKind
        self.subscriptionID = subscriptionID
        self.isPruned = isPruned
    }

    /// Reads the `userInfo` of a remote notification with `CKNotification`. It reads no other
    /// value of the dictionary.
    public init(userInfo: [AnyHashable: Any]) {
        guard let notification = CKNotification(fromRemoteNotificationDictionary: userInfo) else {
            self.init(cloudKitKind: nil)
            return
        }
        let kind: CloudKitKind = switch notification.notificationType {
        case .database: .database
        case .recordZone: .recordZone
        case .query: .query
        case .readNotification: .readNotification
        @unknown default: .unknown
        }
        self.init(
            cloudKitKind: kind,
            subscriptionID: notification.subscriptionID,
            isPruned: notification.isPruned
        )
    }

    /// The public part of the log line, for example "CloudKit Database". Not "CloudKit" when
    /// another service sent it.
    public var kindText: String {
        guard let cloudKitKind else { return "Not CloudKit" }
        return "CloudKit \(cloudKitKind.rawValue)" + (isPruned ? ", pruned" : "")
    }
}

/// Records the push registration and each received remote notification, and logs them in the
/// `sync` category. `AppDelegate` gives it the UIKit callbacks in every build. The debug menu
/// shows its values.
///
/// It only records and logs. It never handles a notification: the sync engine (`CKSyncEngine`)
/// gets the CloudKit pushes from the system itself, and schedules its own fetch.
@MainActor @Observable
public final class PushDiagnostics {
    /// The `UIApplication.State` when a notification came. The package does not import UIKit.
    public enum ApplicationState: String, Sendable {
        case active
        case inactive
        case background
    }

    public enum Registration: Equatable, Sendable {
        case registered
        case failed(String)
    }

    /// Nil until the system answers the registration.
    public private(set) var registration: Registration?
    public private(set) var lastNotificationReceived: Date?
    public private(set) var lastNotification: RemoteNotificationSummary?
    /// The remote notifications since launch.
    public private(set) var notificationCount = 0

    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.glistenLog) private var log

    public init() {}

    /// The system gave a device token. The token is never stored or logged.
    public func registrationSucceeded() {
        registration = .registered
        log.notice(.sync, "Push registration succeeded.")
    }

    public func registrationFailed(_ error: any Error) {
        registration = .failed(error.localizedDescription)
        log.error(.sync, "Push registration failed. iCloud changes come down only at the next sync.", error: error)
    }

    /// A remote notification came. The app delegate calls the fetch completion handler itself.
    /// The message tells whether there is a subscription id. The id itself is private.
    public func remoteNotificationReceived(
        _ summary: RemoteNotificationSummary,
        applicationState: ApplicationState
    ) {
        lastNotificationReceived = now
        lastNotification = summary
        notificationCount += 1
        let subscription = summary.subscriptionID == nil ? "no subscription id" : "with subscription id"
        log.notice(
            .sync,
            "Remote notification received: \(summary.kindText), \(subscription), app \(applicationState.rawValue).",
            privateDetail: summary.subscriptionID.map { "subscription \($0)" }
        )
    }
}
