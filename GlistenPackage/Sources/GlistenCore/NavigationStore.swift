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
}
