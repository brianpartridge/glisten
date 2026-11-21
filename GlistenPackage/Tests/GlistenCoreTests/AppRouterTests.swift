//
//  AppRouterTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies { try $0.bootstrapDatabase() })
@MainActor
struct AppRouterTests {

    @Test func handleIncomingURLSelectsResolvedProfile() {
        let profileManager = ProfileManager()
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let firstProfile = Profile(name: "Emma", birthday: testBirthday)
        let secondProfile = Profile(name: "Liam", birthday: testBirthday)
        profileManager.addProfile(firstProfile)
        profileManager.addProfile(secondProfile)
        navigationStore.navigateToProfile(id: firstProfile.id)
        router.connect(profileManager: profileManager, navigationStore: navigationStore)
        router.handleIncomingURL(URL(string: "glisten:/profile/\(secondProfile.id.uuidString)")!)
        #expect(navigationStore.selectedProfileId == secondProfile.id)
    }

    @Test func invalidURLLeavesCurrentSelectionUnchanged() {
        let profileManager = ProfileManager()
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        profileManager.addProfile(profile)
        navigationStore.navigateToProfile(id: profile.id)
        router.connect(profileManager: profileManager, navigationStore: navigationStore)
        router.handleIncomingURL(URL(string: "glisten:/unknown/\(profile.id.uuidString)")!)
        #expect(navigationStore.selectedProfileId == profile.id)
    }

    @Test func pendingDeepLinkAppliesAfterConnect() {
        let profileManager = ProfileManager()
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        profileManager.addProfile(profile)
        router.handle(.profileDetail(identifier: profile.id.uuidString))
        router.connect(profileManager: profileManager, navigationStore: navigationStore)
        #expect(navigationStore.selectedProfileId == profile.id)
    }

    @Test func notificationUserInfoSelectsResolvedProfile() {
        let profileManager = ProfileManager()
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let firstProfile = Profile(name: "Emma", birthday: testBirthday)
        let secondProfile = Profile(name: "Liam", birthday: testBirthday)
        profileManager.addProfile(firstProfile)
        profileManager.addProfile(secondProfile)
        navigationStore.navigateToProfile(id: firstProfile.id)
        router.connect(profileManager: profileManager, navigationStore: navigationStore)
        router.handleNotificationUserInfo(RealNotificationScheduler.notificationUserInfo(profileId: secondProfile.id, period: "morning"))
        #expect(navigationStore.selectedProfileId == secondProfile.id)
    }
}
