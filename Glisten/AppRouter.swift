//
//  AppRouter.swift
//  Glisten
//

import Foundation

@MainActor @Observable
final class AppRouter {
    private var profileManager: ProfileManager?
    private var navigationStore: NavigationStore?
    private var pendingDeepLink: DeepLink?

    func connect(profileManager: ProfileManager, navigationStore: NavigationStore) {
        self.profileManager = profileManager
        self.navigationStore = navigationStore
        applyPendingDeepLinkIfNeeded()
    }

    func handleIncomingURL(_ url: URL) {
        guard let deepLink = DeepLink.parse(url) else { return }
        handle(deepLink)
    }

    func handleNotificationUserInfo(_ userInfo: [AnyHashable: Any]) {
        guard let urlString = userInfo["url"] as? String,
              let url = URL(string: urlString) else {
            return
        }

        handleIncomingURL(url)
    }

    func handle(_ deepLink: DeepLink) {
        guard let profileManager, let navigationStore else {
            pendingDeepLink = deepLink
            return
        }

        guard let profileId = profileManager.resolve(deepLink) else { return }
        navigationStore.navigateToProfile(id: profileId)
    }

    private func applyPendingDeepLinkIfNeeded() {
        guard let deepLink = pendingDeepLink else { return }
        pendingDeepLink = nil
        handle(deepLink)
    }
}
