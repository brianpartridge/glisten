//
//  ProfileListViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import Glisten

@MainActor
struct ProfileListViewModelTests {

    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func addProfileButtonTappedCreatesChildVM() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileListViewModel(profileManager: manager)

        #expect(vm.profileCreationViewModel == nil)
        #expect(vm.state.showingCreateProfile == false)

        vm.addProfileButtonTapped()

        #expect(vm.profileCreationViewModel != nil)
        #expect(vm.state.showingCreateProfile == true)
    }

    @Test func profileSelectedUpdatesState() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileListViewModel(profileManager: manager)
        let profile = Profile(name: "Emma")

        vm.profileSelected(profile)

        #expect(vm.state.selectedProfile?.id == profile.id)
        #expect(vm.state.shouldNavigateToDetail == true)
    }

    @Test func profilesRefreshAfterCreation() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileListViewModel(profileManager: manager)

        #expect(vm.profiles.isEmpty)

        let profile = Profile(name: "New Kid")
        manager.addProfile(profile)
        vm.refreshProfiles()

        #expect(vm.profiles.count == 1)
        #expect(vm.profiles.first?.name == "New Kid")
    }

    @Test func profilesRefreshAfterDeletion() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let profile = Profile(name: "ToDelete")
        manager.addProfile(profile)

        let vm = ProfileListViewModel(profileManager: manager)
        #expect(vm.profiles.count == 1)

        manager.deleteProfile(profile)
        vm.refreshProfiles()

        #expect(vm.profiles.isEmpty)
    }

    @Test func makeProfileDetailViewModelReturnsVM() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)

        let vm = ProfileListViewModel(profileManager: manager)
        let detailVM = vm.makeProfileDetailViewModel(for: profile.id)

        #expect(detailVM.state.profileName == "Emma")
    }
}
