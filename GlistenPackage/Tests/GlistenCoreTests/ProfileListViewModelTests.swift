//
//  ProfileListViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct ProfileListViewModelTests {

    private func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeVM(manager: ProfileManager? = nil) -> ProfileListViewModel {
        let mgr = manager ?? ProfileManager(userDefaults: makeDefaults())
        return ProfileListViewModel(
            profileManager: mgr,
            navigationStore: NavigationStore(),
            makePhotoService: { FakePhotoService() }
        )
    }

    @Test func addProfileButtonTappedCreatesChildVM() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileListViewModel(profileManager: manager, navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })

        #expect(vm.profileCreationViewModel == nil)
        #expect(vm.state.activeSheet == nil)

        vm.addProfileButtonTapped()

        #expect(vm.profileCreationViewModel != nil)
        #expect(vm.state.activeSheet == .createProfile)
    }

    @Test func profileSelectedUpdatesNavigationStore() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileListViewModel(profileManager: manager, navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
        let profile = Profile(name: "Emma")

        vm.profileSelected(profile)

        #expect(vm.navigationStore.selectedProfileId == profile.id)
    }

    @Test func navigateToProfileReplacesSelectedProfile() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let firstProfile = Profile(name: "Emma")
        let secondProfile = Profile(name: "Liam")
        manager.addProfile(firstProfile)
        manager.addProfile(secondProfile)

        let vm = ProfileListViewModel(profileManager: manager, navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })

        vm.navigateToProfile(id: firstProfile.id)
        #expect(vm.navigationStore.selectedProfileId == firstProfile.id)

        vm.navigateToProfile(id: secondProfile.id)
        #expect(vm.navigationStore.selectedProfileId == secondProfile.id)
    }

    @Test func profilesRefreshAfterCreation() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let vm = ProfileListViewModel(profileManager: manager, navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })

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

        let vm = ProfileListViewModel(profileManager: manager, navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
        #expect(vm.profiles.count == 1)

        manager.deleteProfile(profile)
        vm.refreshProfiles()

        #expect(vm.profiles.isEmpty)
    }

    @Test func makeProfileDetailViewModelReturnsVM() {
        let manager = ProfileManager(userDefaults: makeDefaults())
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)

        let vm = ProfileListViewModel(profileManager: manager, navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
        let detailVM = vm.makeProfileDetailViewModel(for: profile.id)

        #expect(detailVM.state.profileName == "Emma")
    }
}
