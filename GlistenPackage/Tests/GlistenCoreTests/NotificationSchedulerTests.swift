//
//  NotificationSchedulerTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct NotificationSchedulerTests {
    @Test func notificationUserInfoIncludesCanonicalURL() {
        let profileId = UUID(-1)

        let userInfo = RealNotificationScheduler.notificationUserInfo(profileId: profileId, period: "morning")

        #expect(userInfo["url"] as? String == "glisten:/profile/\(profileId.uuidString)")
        #expect(userInfo["period"] as? String == "morning")
    }

    @Test func notificationUserInfoUsesURLForTestPayloadsToo() {
        let profileId = UUID(-2)

        let userInfo = RealNotificationScheduler.notificationUserInfo(profileId: profileId, period: "test")

        #expect(userInfo["url"] as? String == "glisten:/profile/\(profileId.uuidString)")
        #expect(userInfo["period"] as? String == "test")
    }
}
