//
//  ProfileManagerTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies { try $0.bootstrapDatabase() })
@MainActor
struct ProfileManagerTests {

    @Test func addProfile() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        #expect(manager.profiles.count == 1)
        #expect(manager.profiles.first?.name == "Test")
    }

    @Test(arguments: ImageRevealStyle.allCases)
    func everyRevealStyleSavesAndLoads(style: ImageRevealStyle) {
        let profile = Profile(name: "Style", birthday: testBirthday, imageRevealStyle: style)
        ProfileManager().addProfile(profile)
        // A new manager reads the profile back from the database.
        #expect(ProfileManager().getProfile(by: profile.id)?.imageRevealStyle == style)
    }

    @Test func getByID() {
        let manager = ProfileManager()
        let profile = Profile(name: "Lookup", birthday: testBirthday)
        manager.addProfile(profile)
        let found = manager.getProfile(by: profile.id)
        #expect(found?.id == profile.id)
    }

    @Test func getUnknownIDReturnsNil() {
        let manager = ProfileManager()
        #expect(manager.getProfile(by: UUID(-1)) == nil)
    }

    @Test func resolveProfileDetailByUUID() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let found = manager.resolve(.profileDetail(identifier: profile.id.uuidString))
        #expect(found == profile.id)
    }

    @Test func resolveProfileDetailByCaseInsensitiveName() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let found = manager.resolve(.profileDetail(identifier: "emma"))
        #expect(found == profile.id)
    }

    @Test func resolveProfileDetailByNameUsesFirstStoredMatch() {
        let manager = ProfileManager()
        let firstProfile = Profile(name: "Emma", birthday: testBirthday)
        let secondProfile = Profile(name: "emma", birthday: testBirthday)
        manager.addProfile(firstProfile)
        manager.addProfile(secondProfile)
        let found = manager.resolve(.profileDetail(identifier: "EMMA"))
        #expect(found == firstProfile.id)
    }

    @Test func resolveProfileDetailReturnsNilWhenUnknown() {
        let manager = ProfileManager()
        let found = manager.resolve(.profileDetail(identifier: "unknown"))
        #expect(found == nil)
    }

    @Test func updateProfile() {
        let manager = ProfileManager()
        var profile = Profile(name: "Original", birthday: testBirthday)
        manager.addProfile(profile)
        profile.name = "Updated"
        manager.updateProfile(profile)
        #expect(manager.profiles.first?.name == "Updated")
    }

    @Test func deleteProfile() {
        let manager = ProfileManager()
        let profile = Profile(name: "ToDelete", birthday: testBirthday)
        manager.addProfile(profile)
        manager.deleteProfile(profile)
        #expect(manager.profiles.isEmpty)
    }

    @Test func eventsForProfile() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: testNow)
        manager.addEvent(event)
        let events = manager.events(for: profile.id)
        #expect(events.count == 1)
        #expect(events.first?.id == event.id)
    }

    @Test func deleteEventRemovesFromProfile() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: testNow)
        manager.addEvent(event)
        manager.deleteEvent(event)
        #expect(manager.events(for: profile.id).isEmpty)
    }

    @Test func deleteProfileCascadesToEvents() {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: testNow))
        manager.deleteProfile(profile)
        #expect(manager.events(for: profile.id).isEmpty)
    }

    @Test func crossInstancePersistence() {
        let manager1 = ProfileManager()
        manager1.addProfile(Profile(name: "Persisted", birthday: testBirthday))
        let manager2 = ProfileManager()
        #expect(manager2.profiles.count == 1)
        #expect(manager2.profiles.first?.name == "Persisted")
    }
}
