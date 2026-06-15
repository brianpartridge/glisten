//
//  AppRouterTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct AppRouterTests {
    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func handleIncomingURLSelectsResolvedProfile() {
        let profileManager = ProfileManager(userDefaults: makeDefaults())
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let firstProfile = Profile(name: "Emma")
        let secondProfile = Profile(name: "Liam")
        profileManager.addProfile(firstProfile)
        profileManager.addProfile(secondProfile)
        navigationStore.navigateToProfile(id: firstProfile.id)
        router.connect(profileManager: profileManager, navigationStore: navigationStore)

        router.handleIncomingURL(URL(string: "glisten:/profile/\(secondProfile.id.uuidString)")!)

        #expect(navigationStore.selectedProfileId == secondProfile.id)
    }

    @Test func invalidURLLeavesCurrentSelectionUnchanged() {
        let profileManager = ProfileManager(userDefaults: makeDefaults())
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let profile = Profile(name: "Emma")
        profileManager.addProfile(profile)
        navigationStore.navigateToProfile(id: profile.id)
        router.connect(profileManager: profileManager, navigationStore: navigationStore)

        router.handleIncomingURL(URL(string: "glisten:/unknown/\(profile.id.uuidString)")!)

        #expect(navigationStore.selectedProfileId == profile.id)
    }

    @Test func pendingDeepLinkAppliesAfterConnect() {
        let profileManager = ProfileManager(userDefaults: makeDefaults())
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let profile = Profile(name: "Emma")
        profileManager.addProfile(profile)

        router.handle(.profileDetail(identifier: profile.id.uuidString))
        router.connect(profileManager: profileManager, navigationStore: navigationStore)

        #expect(navigationStore.selectedProfileId == profile.id)
    }

    @Test func notificationUserInfoSelectsResolvedProfile() {
        let profileManager = ProfileManager(userDefaults: makeDefaults())
        let navigationStore = NavigationStore()
        let router = AppRouter()
        let firstProfile = Profile(name: "Emma")
        let secondProfile = Profile(name: "Liam")
        profileManager.addProfile(firstProfile)
        profileManager.addProfile(secondProfile)
        navigationStore.navigateToProfile(id: firstProfile.id)
        router.connect(profileManager: profileManager, navigationStore: navigationStore)

        router.handleNotificationUserInfo(RealNotificationScheduler.notificationUserInfo(profileId: secondProfile.id, period: "morning"))

        #expect(navigationStore.selectedProfileId == secondProfile.id)
    }
}
