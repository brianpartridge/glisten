//
//  NavigationStore.swift
//  Glisten
//

import Foundation

@MainActor @Observable
final class NavigationStore {
    var selectedProfileId: UUID?
    var shouldNavigateToDetail: Bool = false
    var shouldShowOnboardingCreate: Bool = false

    func navigateToProfile(id: UUID) {
        selectedProfileId = id
        shouldNavigateToDetail = true
    }

    func clearNavigation() {
        shouldNavigateToDetail = false
        selectedProfileId = nil
    }
}
