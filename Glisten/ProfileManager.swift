//
//  ProfileManager.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Foundation
import Combine

/// Manages profile data persistence and provides observable updates
@MainActor
class ProfileManager: ObservableObject {
    @Published var profiles: [Profile] = []

    private let storageKey = "brushing.profiles"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        loadProfiles()
    }
    
    // MARK: - Persistence
    
    private func loadProfiles() {
        guard let data = userDefaults.data(forKey: storageKey) else {
            profiles = []
            return
        }
        
        do {
            let decoder = JSONDecoder()
            profiles = try decoder.decode([Profile].self, from: data)
        } catch {
            print("Failed to load profiles: \(error)")
            profiles = []
        }
    }
    
    private func saveProfiles() {
        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(profiles)
            userDefaults.set(data, forKey: storageKey)
        } catch {
            print("Failed to save profiles: \(error)")
        }
    }
    
    // MARK: - Profile Management
    
    func addProfile(_ profile: Profile) {
        profiles.append(profile)
        saveProfiles()
    }
    
    func updateProfile(_ profile: Profile) {
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
            saveProfiles()
        }
    }
    
    func deleteProfile(_ profile: Profile) {
        profiles.removeAll { $0.id == profile.id }
        saveProfiles()
    }
    
    func getProfile(by id: UUID) -> Profile? {
        profiles.first { $0.id == id }
    }
}

