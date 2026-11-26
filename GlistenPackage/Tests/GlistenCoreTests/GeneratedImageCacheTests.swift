//
//  GeneratedImageCacheTests.swift
//  GlistenTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

@Suite(.dependencies {
    $0.calendar = testCalendar
    $0.preparedImageStore = .inMemory()
    try $0.bootstrapDatabase()
})
@MainActor
struct GeneratedImageCacheTests {
    @Dependency(\.preparedImageStore) private var store

    private func cache(_ count: Int, for profileID: UUID) {
        for index in 0..<count {
            store.save(
                PreparedImage(imageData: Data("\(index)".utf8), seedPhotoIdentifier: "seed", style: .animation),
                profileID
            )
        }
    }

    @Test func eachProfileHasItsOwnCache() {
        let emma = UUID()
        let noah = UUID()
        cache(2, for: emma)
        cache(1, for: noah)

        store.removeAll(emma)

        #expect(store.load(emma).isEmpty)
        #expect(store.load(noah).count == 1)
    }

    @Test func deletingAProfileClearsItsCache() {
        let manager = ProfileManager()
        let emma = Profile(name: "Emma", birthday: testBirthday)
        let noah = Profile(name: "Noah", birthday: testBirthday)
        manager.addProfile(emma)
        manager.addProfile(noah)
        cache(3, for: emma.id)
        cache(2, for: noah.id)

        manager.deleteProfile(emma)

        #expect(store.load(emma.id).isEmpty)
        #expect(store.load(noah.id).count == 2)
    }

    @Test func orphanedCachesAreRemoved() {
        let manager = ProfileManager()
        let emma = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(emma)
        let deletedProfileID = UUID()
        cache(1, for: emma.id)
        cache(2, for: deletedProfileID)

        manager.removeOrphanedImageCaches()

        #expect(store.load(emma.id).count == 1)
        #expect(store.load(deletedProfileID).isEmpty)
        #expect(store.profileIDs() == [emma.id])
    }

    @Test func importRemovesTheCachesOfReplacedProfiles() throws {
        let manager = ProfileManager()
        let emma = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(emma)
        let data = try manager.exportData()
        let extra = Profile(name: "Extra", birthday: testBirthday)
        manager.addProfile(extra)
        cache(1, for: emma.id)
        cache(1, for: extra.id)

        try manager.importProfiles(from: data)

        #expect(store.load(emma.id).count == 1)
        #expect(store.load(extra.id).isEmpty)
    }

    #if DEBUG_MENU
    @Test func debugButtonClearsTheProfileCache() async {
        let manager = ProfileManager()
        let emma = Profile(name: "Emma", birthday: testBirthday)
        let noah = Profile(name: "Noah", birthday: testBirthday)
        manager.addProfile(emma)
        manager.addProfile(noah)
        cache(3, for: emma.id)
        cache(1, for: noah.id)
        let viewModel = ProfileCreationViewModel(profileManager: manager, existingProfile: emma, dismiss: {})

        await viewModel.clearGeneratedImagesButtonTapped()

        #expect(store.load(emma.id).isEmpty)
        #expect(store.load(noah.id).count == 1)
        #expect(viewModel.state.generatedImageCacheMessage == "Removed 3 generated images.")

        await viewModel.clearGeneratedImagesButtonTapped()
        #expect(viewModel.state.generatedImageCacheMessage == "Removed 0 generated images.")
    }

    @Test func debugButtonSaysOneImage() async {
        let manager = ProfileManager()
        let emma = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(emma)
        cache(1, for: emma.id)
        let viewModel = ProfileCreationViewModel(profileManager: manager, existingProfile: emma, dismiss: {})

        await viewModel.clearGeneratedImagesButtonTapped()

        #expect(viewModel.state.generatedImageCacheMessage == "Removed 1 generated image.")
    }
    #endif
}
