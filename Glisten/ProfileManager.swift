//
//  ProfileManager.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Foundation

/// Manages profile data persistence and provides observable updates
@MainActor @Observable
final class ProfileManager {
    var profiles: [Profile] = []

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

    func resolve(_ deepLink: DeepLink) -> UUID? {
        switch deepLink {
        case .profileDetail(let identifier):
            if let profileId = UUID(uuidString: identifier),
               let profile = getProfile(by: profileId) {
                return profile.id
            }

            return profiles.first {
                $0.name.caseInsensitiveCompare(identifier) == .orderedSame
            }?.id
        }
    }

    // MARK: - Import / Export

    func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        return try encoder.encode(profiles)
    }

    func importProfiles(from data: Data) throws {
        let decoder = JSONDecoder()
        let imported = try decoder.decode([Profile].self, from: data)
        profiles = imported
        saveProfiles()
    }
}
