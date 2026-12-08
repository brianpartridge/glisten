//
//  PushDiagnosticsTests.swift
//  GlistenTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

struct RemoteNotificationSummaryTests {
    /// The payload of a CloudKit database notification, as the sync engine subscription sends it.
    private static var databasePayload: [AnyHashable: Any] {
        [
            "aps": ["content-available": 1],
            "ck": ["ce": 2, "cid": "iCloud.example", "nid": "notification-1", "met": ["dbs": 1, "sid": "subscription-1"]]
        ]
    }

    @Test func aCloudKitDatabasePushGivesItsKindAndSubscription() {
        let summary = RemoteNotificationSummary(userInfo: Self.databasePayload)

        #expect(summary == RemoteNotificationSummary(cloudKitKind: .database, subscriptionID: "subscription-1"))
        #expect(summary.isCloudKit)
        #expect(summary.kindText == "CloudKit Database")
    }

    @Test func aPushFromAnotherServiceIsNotCloudKit() {
        let summary = RemoteNotificationSummary(userInfo: ["aps": ["content-available": 1]])

        #expect(summary == RemoteNotificationSummary(cloudKitKind: nil))
        #expect(!summary.isCloudKit)
        #expect(summary.kindText == "Not CloudKit")
    }

    @Test func aPrunedPushSaysSo() {
        let summary = RemoteNotificationSummary(cloudKitKind: .recordZone, isPruned: true)

        #expect(summary.kindText == "CloudKit Record Zone, pruned")
    }
}

@Suite(.dependencies {
    $0.date.now = testNow
})
@MainActor
struct PushDiagnosticsTests {
    private struct RegistrationError: Error, LocalizedError {
        var errorDescription: String? { "no aps-environment" }
    }

    @Test func registrationSuccessIsRecordedAndLoggedWithNoToken() {
        let recorder = LogRecorder()
        let diagnostics = withDependencies { $0.glistenLog = recorder.log } operation: { PushDiagnostics() }

        diagnostics.registrationSucceeded()

        #expect(diagnostics.registration == .registered)
        #expect(recorder.entries == [GlistenLog.Entry(
            level: .notice, category: .sync, message: "Push registration succeeded."
        )])
    }

    @Test func registrationFailureIsRecordedAndLoggedAsAnError() throws {
        let recorder = LogRecorder()
        let diagnostics = withDependencies { $0.glistenLog = recorder.log } operation: { PushDiagnostics() }

        diagnostics.registrationFailed(RegistrationError())

        #expect(diagnostics.registration == .failed("no aps-environment"))
        let entry = try #require(recorder.entries.first)
        #expect(recorder.entries.count == 1)
        #expect(entry.level == .error)
        #expect(entry.category == .sync)
    }

    @Test func eachPushIsCountedAndLoggedWithThePrivateSubscription() {
        let recorder = LogRecorder()
        let diagnostics = withDependencies { $0.glistenLog = recorder.log } operation: { PushDiagnostics() }
        let summary = RemoteNotificationSummary(cloudKitKind: .database, subscriptionID: "subscription-1")

        diagnostics.remoteNotificationReceived(summary, applicationState: .background)
        diagnostics.remoteNotificationReceived(RemoteNotificationSummary(cloudKitKind: nil), applicationState: .active)

        #expect(diagnostics.notificationCount == 2)
        #expect(diagnostics.lastNotificationReceived == testNow)
        #expect(diagnostics.lastNotification == RemoteNotificationSummary(cloudKitKind: nil))
        #expect(recorder.entries == [
            GlistenLog.Entry(
                level: .notice,
                category: .sync,
                message: "Remote notification received: CloudKit Database, with subscription id, app background.",
                privateDetail: "subscription subscription-1"
            ),
            GlistenLog.Entry(
                level: .notice,
                category: .sync,
                message: "Remote notification received: Not CloudKit, no subscription id, app active."
            )
        ])
    }
}

struct SyncActivityTests {
    @Test func noChangeGivesNoNotice() {
        let activity = SyncActivity(isFetching: true, isSending: false)

        #expect(SyncActivity.notices(from: activity, to: activity).isEmpty)
    }

    @Test func eachStartAndEndGivesANotice() {
        let idle = SyncActivity()
        let both = SyncActivity(isFetching: true, isSending: true)

        #expect(SyncActivity.notices(from: idle, to: both) == ["Sync fetch started.", "Sync send started."])
        #expect(SyncActivity.notices(from: both, to: idle) == ["Sync fetch ended.", "Sync send ended."])
        #expect(SyncActivity.notices(from: idle, to: SyncActivity(isSending: true)) == ["Sync send started."])
    }
}
