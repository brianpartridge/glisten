//
//  AppRouterTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies {
    $0.uuid = .incrementing
    try $0.bootstrapDatabase()
})
@MainActor
struct AppRouterTests {

    @Test func handleIncomingURLSelectsResolvedProfile() {
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let firstProfile = Profile(id: UUID(-1001), name: "Emma", birthday: testBirthday)
        let secondProfile = Profile(id: UUID(-1002), name: "Liam", birthday: testBirthday)
        insertProfile(firstProfile)
        insertProfile(secondProfile)
        navigationStore.navigateToProfile(id: firstProfile.id)
        router.connect(navigationStore: navigationStore)
        router.handleIncomingURL(URL(string: "glisten:/profile/\(secondProfile.id.uuidString)")!)
        #expect(navigationStore.selectedProfileId == secondProfile.id)
    }

    @Test func invalidURLLeavesCurrentSelectionUnchanged() {
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let profile = Profile(id: UUID(-1003), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        navigationStore.navigateToProfile(id: profile.id)
        router.connect(navigationStore: navigationStore)
        router.handleIncomingURL(URL(string: "glisten:/unknown/\(profile.id.uuidString)")!)
        #expect(navigationStore.selectedProfileId == profile.id)
    }

    @Test func pendingDeepLinkAppliesAfterConnect() {
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let profile = Profile(id: UUID(-1004), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        router.handle(.profileDetail(identifier: profile.id.uuidString))
        router.connect(navigationStore: navigationStore)
        #expect(navigationStore.selectedProfileId == profile.id)
    }

    @Test func notificationUserInfoSelectsResolvedProfile() {
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let firstProfile = Profile(id: UUID(-1005), name: "Emma", birthday: testBirthday)
        let secondProfile = Profile(id: UUID(-1006), name: "Liam", birthday: testBirthday)
        insertProfile(firstProfile)
        insertProfile(secondProfile)
        navigationStore.navigateToProfile(id: firstProfile.id)
        router.connect(navigationStore: navigationStore)
        router.handleNotificationUserInfo(RealNotificationScheduler.notificationUserInfo(profileId: secondProfile.id, period: "morning"))
        #expect(navigationStore.selectedProfileId == secondProfile.id)
    }

    /// The router reads the database at the link, so a profile that was just written opens.
    @Test func linkToAProfileWrittenJustBeforeOpensIt() {
        let navigationStore = NavigationStore()
        let router = AppRouter()
        router.connect(navigationStore: navigationStore)
        let profile = Profile(id: UUID(-1), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        router.handle(.profileDetail(identifier: "emma"))
        #expect(navigationStore.selectedProfileId == profile.id)
    }

    @Test func linkToAnUnknownProfileDoesNothing() {
        let navigationStore = NavigationStore()
        let router = AppRouter()
        router.connect(navigationStore: navigationStore)
        router.handle(.profileDetail(identifier: "unknown"))
        #expect(navigationStore.selectedProfileId == nil)
    }
}
