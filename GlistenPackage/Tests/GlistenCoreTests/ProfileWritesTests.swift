//
//  ProfileWritesTests.swift
//  GlistenTests
//

import Testing
import Foundation
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies { try $0.bootstrapDatabase() })
@MainActor
struct ProfileWritesTests {

    @Test func addProfile() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        #expect(allProfiles().count == 1)
        #expect(allProfiles().first?.name == "Test")
    }

    /// The insert names each column, so it stores each value of the profile.
    @Test func insertStoresEachColumn() {
        let profile = Profile(
            id: UUID(-1),
            name: "Emma",
            birthday: testBirthday,
            avatarImageData: Data([1, 2, 3]),
            selectedAlbumIdentifier: "album",
            imageRevealStyle: .flip,
            tintColor: .pink,
            brushingReminder: BrushingReminder(
                morningEnabled: true,
                morningHour: 6,
                morningMinute: 45,
                eveningEnabled: true,
                eveningHour: 19,
                eveningMinute: 15
            ),
            lastCelebratedMilestone: 7,
            celebratedStreakStart: testNow
        )
        insertProfile(profile)
        #expect(storedProfile(profile.id) == profile)
    }

    @Test(arguments: ImageRevealStyle.allCases)
    func everyRevealStyleSavesAndLoads(style: ImageRevealStyle) {
        let profile = Profile(name: "Style", birthday: testBirthday, imageRevealStyle: style)
        insertProfile(profile)
        #expect(storedProfile(profile.id)?.imageRevealStyle == style)
    }

    @Test func getByID() {
        let profile = Profile(name: "Lookup", birthday: testBirthday)
        insertProfile(profile)
        let found = storedProfile(profile.id)
        #expect(found?.id == profile.id)
    }

    @Test func getUnknownIDReturnsNil() {
        #expect(storedProfile(UUID(-1)) == nil)
    }

    @Test func updateWritesTheEditedFields() {
        var profile = Profile(name: "Original", birthday: testBirthday)
        insertProfile(profile)
        profile.name = "Updated"
        updateProfile(profile)
        #expect(allProfiles().first?.name == "Updated")
    }

    @Test func deleteRemovesTheProfile() {
        let profile = Profile(name: "ToDelete", birthday: testBirthday)
        insertProfile(profile)
        deleteProfile(profile)
        #expect(allProfiles().isEmpty)
    }

    @Test func eventsForProfile() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: testNow)
        insertEvent(event)
        let events = storedEvents(for: profile.id)
        #expect(events.count == 1)
        #expect(events.first?.id == event.id)
    }

    @Test func deleteEventRemovesFromProfile() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        let event = BrushingEvent(profileID: profile.id, timestamp: testNow)
        insertEvent(event)
        deleteEvent(event)
        #expect(storedEvents(for: profile.id).isEmpty)
    }

    @Test func deleteProfileCascadesToEvents() {
        let profile = Profile(name: "Test", birthday: testBirthday)
        insertProfile(profile)
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: testNow))
        deleteProfile(profile)
        #expect(storedEvents(for: profile.id).isEmpty)
    }

    /// The fetch of `ProfileManager` reads the stored profiles at init.
    @Test func managerFetchReadsTheStoredProfilesAtInit() {
        insertProfile(Profile(name: "Persisted", birthday: testBirthday))
        let manager = ProfileManager()
        #expect(manager.profiles.count == 1)
        #expect(manager.profiles.first?.name == "Persisted")
    }
}

// MARK: - Deep link resolution

struct DeepLinkProfileIDTests {
    private let emma = Profile(id: UUID(-1), name: "Emma", birthday: testBirthday)

    @Test func resolveProfileDetailByUUID() {
        let found = DeepLink.profileDetail(identifier: emma.id.uuidString).profileID(in: [emma])
        #expect(found == emma.id)
    }

    @Test func resolveProfileDetailByCaseInsensitiveName() {
        let found = DeepLink.profileDetail(identifier: "emma").profileID(in: [emma])
        #expect(found == emma.id)
    }

    @Test func resolveProfileDetailByNameUsesFirstMatch() {
        let second = Profile(id: UUID(-2), name: "emma", birthday: testBirthday)
        let found = DeepLink.profileDetail(identifier: "EMMA").profileID(in: [emma, second])
        #expect(found == emma.id)
    }

    @Test func resolveProfileDetailReturnsNilWhenUnknown() {
        #expect(DeepLink.profileDetail(identifier: "unknown").profileID(in: [emma]) == nil)
    }

    /// A UUID of a profile that is not in the list does not match, also when a name matches it.
    @Test func unknownUUIDMatchesNoProfile() {
        #expect(DeepLink.profileDetail(identifier: UUID(-9).uuidString).profileID(in: [emma]) == nil)
    }
}
