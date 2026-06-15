//
//  ProfileManagerTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct ProfileManagerTests {

    /// Creates a fresh UserDefaults suite for test isolation.
    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func addProfile() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        let profile = Profile(name: "Test")
        manager.addProfile(profile)
        #expect(manager.profiles.count == 1)
        #expect(manager.profiles.first?.name == "Test")
    }

    @Test func getByID() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        let profile = Profile(name: "Lookup")
        manager.addProfile(profile)
        let found = manager.getProfile(by: profile.id)
        #expect(found?.id == profile.id)
    }

    @Test func getUnknownIDReturnsNil() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        #expect(manager.getProfile(by: UUID()) == nil)
    }

    @Test func resolveProfileDetailByUUID() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)

        let found = manager.resolve(.profileDetail(identifier: profile.id.uuidString))

        #expect(found == profile.id)
    }

    @Test func resolveProfileDetailByCaseInsensitiveName() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)

        let found = manager.resolve(.profileDetail(identifier: "emma"))

        #expect(found == profile.id)
    }

    @Test func resolveProfileDetailByNameUsesFirstStoredMatch() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        let firstProfile = Profile(name: "Emma")
        let secondProfile = Profile(name: "emma")
        manager.addProfile(firstProfile)
        manager.addProfile(secondProfile)

        let found = manager.resolve(.profileDetail(identifier: "EMMA"))

        #expect(found == firstProfile.id)
    }

    @Test func resolveProfileDetailReturnsNilWhenUnknown() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)

        let found = manager.resolve(.profileDetail(identifier: "unknown"))

        #expect(found == nil)
    }

    @Test func updateProfile() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        var profile = Profile(name: "Original")
        manager.addProfile(profile)
        profile.name = "Updated"
        manager.updateProfile(profile)
        #expect(manager.profiles.first?.name == "Updated")
    }

    @Test func deleteProfile() {
        let defaults = makeDefaults()
        let manager = ProfileManager(userDefaults: defaults)
        let profile = Profile(name: "ToDelete")
        manager.addProfile(profile)
        manager.deleteProfile(profile)
        #expect(manager.profiles.isEmpty)
    }

    @Test func profileDecodesWithoutBrushingReminder() {
        // Simulate JSON from before brushingReminder was added
        let json = """
        [{
            "id": "00000000-0000-0000-0000-000000000001",
            "name": "Legacy",
            "birthday": 0,
            "imageRevealStyle": "Fade",
            "tintColor": "Blue",
            "brushingEvents": []
        }]
        """
        let defaults = makeDefaults()
        defaults.set(json.data(using: .utf8), forKey: "brushing.profiles")

        let manager = ProfileManager(userDefaults: defaults)
        #expect(manager.profiles.count == 1)
        #expect(manager.profiles.first?.brushingReminder == .default)
    }

    @Test func crossInstancePersistence() {
        let defaults = makeDefaults()
        let manager1 = ProfileManager(userDefaults: defaults)
        manager1.addProfile(Profile(name: "Persisted"))
        // A second manager reading the same defaults should see the profile
        let manager2 = ProfileManager(userDefaults: defaults)
        #expect(manager2.profiles.count == 1)
        #expect(manager2.profiles.first?.name == "Persisted")
    }
}
