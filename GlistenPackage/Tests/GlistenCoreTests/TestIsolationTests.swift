//
//  TestIsolationTests.swift
//  GlistenTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

// MARK: - Database

@MainActor
struct BootstrapDatabaseIsolationTests {
    private func temporaryDatabaseFiles() throws -> Set<String> {
        let names = try FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())
        return Set(names.filter { $0.hasSuffix(".db") })
    }

    @Test func testDatabaseIsInMemoryAndCreatesNoFile() throws {
        let before = try temporaryDatabaseFiles()

        try withDependencies {
            $0.context = .test
            try $0.bootstrapDatabase()
        } operation: {
            @Dependency(\.defaultDatabase) var database
            #expect(database.path == ":memory:")

            let manager = ProfileManager()
            manager.addProfile(Profile(name: "Emma", birthday: testBirthday))
            #expect(manager.profiles.map(\.name) == ["Emma"])
        }

        let after = try temporaryDatabaseFiles()
        #expect(after.subtracting(before).isEmpty)
    }

    @Test func previewDatabaseIsInMemory() throws {
        try withDependencies {
            $0.context = .preview
            try $0.bootstrapDatabase()
        } operation: {
            @Dependency(\.defaultDatabase) var database
            #expect(database.path == ":memory:")
        }
    }
}

// MARK: - Legacy UserDefaults migration

private let legacyProfileID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let legacyEventIDs = [
    UUID(uuidString: "00000000-0000-0000-0000-0000000000E1")!,
    UUID(uuidString: "00000000-0000-0000-0000-0000000000E2")!
]

private func legacyStore() throws -> FakeKeyValueStore {
    let legacy = LegacyProfile(
        id: legacyProfileID,
        name: "Legacy Emma",
        birthday: Date(timeIntervalSince1970: 1_500_000_000),
        avatarImageData: nil,
        selectedAlbumIdentifier: "album-1",
        imageRevealStyle: ImageRevealStyle.bubbles.rawValue,
        tintColor: ProfileColor.pink.rawValue,
        brushingEvents: legacyEventIDs.enumerated().map { index, id in
            LegacyBrushingEvent(
                id: id,
                timestamp: Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 3600),
                photoLocalIdentifier: nil
            )
        },
        brushingReminder: .default
    )
    let data = try JSONEncoder().encode([legacy])
    return FakeKeyValueStore(data: ["brushing.profiles": data])
}

/// Legacy JSON from a version that did not save a birthday.
private func legacyStoreWithoutBirthday() -> FakeKeyValueStore {
    let json = """
    [{"id": "\(legacyProfileID.uuidString)", "name": "No Birthday", "imageRevealStyle": "Bubbles",
      "tintColor": "Blue", "brushingEvents": []}]
    """
    return FakeKeyValueStore(data: ["brushing.profiles": Data(json.utf8)])
}

@MainActor
struct LegacyMigrationTests {
    @Test(.dependencies {
        $0.keyValueStore = try legacyStore()
        try $0.bootstrapDatabase()
    })
    func importsProfilesAndEventsFromKeyValueStore() {
        let manager = ProfileManager()

        #expect(manager.profiles.count == 1)
        let profile = manager.getProfile(by: legacyProfileID)
        #expect(profile?.name == "Legacy Emma")
        #expect(profile?.tintColor == .pink)
        #expect(profile?.selectedAlbumIdentifier == "album-1")
        #expect(Set(manager.events(for: legacyProfileID).map(\.id)) == Set(legacyEventIDs))
    }

    @Test(.dependencies {
        $0.date.now = testNow
        $0.keyValueStore = legacyStoreWithoutBirthday()
        try $0.bootstrapDatabase()
    })
    func legacyProfileWithoutBirthdayGetsTheConfiguredDate() throws {
        let manager = ProfileManager()

        let profile = try #require(manager.getProfile(by: legacyProfileID))
        #expect(profile.birthday == testNow)
    }

    @Test(.dependencies { try $0.bootstrapDatabase() })
    func importsNothingFromEmptyKeyValueStore() {
        let manager = ProfileManager()

        #expect(manager.profiles.isEmpty)
    }
}

// MARK: - Key-value store

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct KeyValueStoreIsolationTests {
    @Test func milestoneWriteGoesToDatabaseAndNotToAnyStore() throws {
        @Dependency(\.keyValueStore) var keyValueStore
        let store = try #require(keyValueStore as? FakeKeyValueStore)

        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let calendar = testCalendar
        let now = testNow
        for offset in -3 ... -1 {
            let day = calendar.date(byAdding: .day, value: offset, to: now)!
            for hour in [8, 20] {
                manager.addEvent(BrushingEvent(
                    profileID: profile.id,
                    timestamp: calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
                ))
            }
        }
        let viewModel = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )

        viewModel.brushingCompleted()

        let key = "streakMilestone.\(profile.id.uuidString)"
        #expect(viewModel.state.streakMilestoneMessage != nil)
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 3)
        #expect(store.keys.isEmpty)
        #expect(UserDefaults.standard.object(forKey: key) == nil)
    }

    @Test func fakeStoreStartsEmptyInEachTest() {
        @Dependency(\.keyValueStore) var keyValueStore
        #expect((keyValueStore as? FakeKeyValueStore)?.keys.isEmpty == true)
    }
}
