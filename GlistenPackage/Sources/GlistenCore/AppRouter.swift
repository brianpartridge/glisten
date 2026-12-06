//
//  AppRouter.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

@MainActor @Observable
public final class AppRouter {
    private var navigationStore: NavigationStore?
    private var pendingDeepLink: DeepLink?

    public init() {}

    /// Connect only after the database is open. A link that comes before is held until then.
    public func connect(navigationStore: NavigationStore) {
        self.navigationStore = navigationStore
        applyPendingDeepLinkIfNeeded()
    }

    public func handleIncomingURL(_ url: URL) {
        guard let deepLink = DeepLink.parse(url) else { return }
        handle(deepLink)
    }

    public func handleNotificationUserInfo(_ userInfo: [AnyHashable: Any]) {
        guard let urlString = userInfo["url"] as? String,
              let url = URL(string: urlString) else {
            return
        }

        handleIncomingURL(url)
    }

    /// Reads the profiles one time and opens the profile that the link names. The read is a
    /// decision in the same run loop as the link, so it does not use a fetch value.
    ///
    /// The database is read at the call, not at init. The app can make the router before a
    /// retry of the bootstrap opens the database.
    public func handle(_ deepLink: DeepLink) {
        guard let navigationStore else {
            pendingDeepLink = deepLink
            return
        }

        @Dependency(\.defaultDatabase) var database
        @Dependency(\.glistenLog) var log

        let profiles = log.withErrorLogging(.database, "The deep link profile read failed. The link does nothing.") {
            try database.read { db in try Profile.inListOrder.fetchAll(db) }
        } ?? []
        guard let profileId = deepLink.profileID(in: profiles) else { return }
        navigationStore.navigateToProfile(id: profileId)
    }

    private func applyPendingDeepLinkIfNeeded() {
        guard let deepLink = pendingDeepLink else { return }
        pendingDeepLink = nil
        handle(deepLink)
    }
}
