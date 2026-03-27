//
//  NavigationStore.swift
//  Glisten
//

import Foundation

@MainActor @Observable
final class NavigationStore {
    var selectedProfileId: UUID?
    var shouldShowOnboardingCreate: Bool = false

    func navigateToProfile(id: UUID) {
        selectedProfileId = id
    }

    func clearNavigation() {
        selectedProfileId = nil
    }
}
