//
//  ProfileCreationViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import UIKit
@testable import Glisten

@MainActor
struct ProfileCreationViewModelTests {

    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func newProfileDefaultState() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileCreationViewModel(profileManager: manager, dismiss: {})

        #expect(vm.state.name == "")
        #expect(vm.state.isEditMode == false)
        #expect(vm.avatarImage == nil)
        #expect(vm.canSave == false)
    }

    @Test func editModePopulatesFromProfile() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let profile = Profile(name: "Emma", tintColor: .pink)
        manager.addProfile(profile)

        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: {}
        )

        #expect(vm.state.name == "Emma")
        #expect(vm.state.tintColor == .pink)
        #expect(vm.state.isEditMode == true)
    }

    @Test func saveCreatesNewProfile() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        var dismissed = false
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            dismiss: { dismissed = true }
        )

        vm.state.name = "New Kid"
        // Create a tiny image for canSave
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1))
        let img = renderer.image { ctx in ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1)) }
        vm.imageSelected(img)

        #expect(vm.canSave == true)
        vm.saveButtonTapped()

        #expect(manager.profiles.count == 1)
        #expect(manager.profiles.first?.name == "New Kid")
        #expect(dismissed == true)
    }

    @Test func saveUpdatesExistingProfile() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let profile = Profile(name: "Old Name", tintColor: .blue)
        manager.addProfile(profile)

        var dismissed = false
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: { dismissed = true }
        )

        vm.state.name = "New Name"
        vm.saveButtonTapped()

        #expect(manager.profiles.first?.name == "New Name")
        #expect(dismissed == true)
    }

    @Test func deleteCallsProfileManagerAndDismisses() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let profile = Profile(name: "ToDelete")
        manager.addProfile(profile)

        var dismissed = false
        var deleteCalled = false
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: { dismissed = true },
            onProfileDeleted: { deleteCalled = true }
        )

        vm.deleteConfirmed()
        #expect(manager.profiles.isEmpty)
        #expect(dismissed == true)
        #expect(deleteCalled == true)
    }

    @Test func deleteButtonTappedShowsConfirmation() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: Profile(name: "Test"),
            dismiss: {}
        )

        #expect(vm.state.showingDeleteConfirmation == false)
        vm.deleteButtonTapped()
        #expect(vm.state.showingDeleteConfirmation == true)
    }

    @Test func cancelDismisses() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        var dismissed = false
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            dismiss: { dismissed = true }
        )

        vm.cancelButtonTapped()
        #expect(dismissed == true)
    }

    @Test func albumSelectedUpdatesState() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileCreationViewModel(profileManager: manager, dismiss: {})

        vm.albumSelected(identifier: "album-id", title: "My Album")
        #expect(vm.state.selectedAlbumIdentifier == "album-id")
        #expect(vm.state.selectedAlbumTitle == "My Album")
    }
}
