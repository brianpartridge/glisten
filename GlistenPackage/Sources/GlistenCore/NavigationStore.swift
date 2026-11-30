//
//  NavigationStore.swift
//  Glisten
//

import Foundation

@MainActor @Observable
public final class NavigationStore {
    public var selectedProfileId: UUID?
    public var shouldShowOnboardingCreate: Bool = false

    public init() {}

    public func navigateToProfile(id: UUID) {
        selectedProfileId = id
    }

    public func clearNavigation() {
        selectedProfileId = nil
    }

    // MARK: - Onboarding

    /// Runs when the welcome screen finishes. The create sheet opens only when there is no
    /// profile. A profile can already be here from iCloud sync.
    public func onboardingCompleted(hasProfiles: Bool) {
        if !hasProfiles {
            shouldShowOnboardingCreate = true
        }
    }

    /// True when profiles came by iCloud sync before the welcome screen finished. Then the app
    /// marks onboarding as complete and opens no create sheet.
    public nonisolated static func shouldCompleteOnboarding(hasCompletedOnboarding: Bool, hasProfiles: Bool) -> Bool {
        !hasCompletedOnboarding && hasProfiles
    }
}
