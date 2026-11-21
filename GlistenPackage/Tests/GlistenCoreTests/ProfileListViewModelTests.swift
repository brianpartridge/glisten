//
//  ProfileListViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Dependencies
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileListViewModelTests {

    private func makeVM(manager: ProfileManager? = nil) -> ProfileListViewModel {
        let mgr = manager ?? ProfileManager()
        return ProfileListViewModel(
            profileManager: mgr,
            navigationStore: NavigationStore(),
            makePhotoService: { FakePhotoService() }
        )
    }

    @Test func addProfileButtonTappedCreatesChildVM() {
        let vm = makeVM()
        #expect(vm.profileCreationViewModel == nil)
        #expect(vm.state.activeSheet == nil)
        vm.addProfileButtonTapped()
        #expect(vm.profileCreationViewModel != nil)
        #expect(vm.state.activeSheet == .createProfile)
    }

    @Test func profileSelectedUpdatesNavigationStore() {
        let vm = makeVM()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        vm.profileSelected(profile)
        #expect(vm.navigationStore.selectedProfileId == profile.id)
    }

    @Test func navigateToProfileReplacesSelectedProfile() {
        let manager = ProfileManager()
        let firstProfile = Profile(name: "Emma", birthday: testBirthday)
        let secondProfile = Profile(name: "Liam", birthday: testBirthday)
        manager.addProfile(firstProfile)
        manager.addProfile(secondProfile)
        let vm = makeVM(manager: manager)
        vm.navigateToProfile(id: firstProfile.id)
        #expect(vm.navigationStore.selectedProfileId == firstProfile.id)
        vm.navigateToProfile(id: secondProfile.id)
        #expect(vm.navigationStore.selectedProfileId == secondProfile.id)
    }

    @Test func profilesRefreshAfterCreation() {
        let manager = ProfileManager()
        let vm = makeVM(manager: manager)
        #expect(vm.profiles.isEmpty)
        manager.addProfile(Profile(name: "New Kid", birthday: testBirthday))
        vm.refreshProfiles()
        #expect(vm.profiles.count == 1)
        #expect(vm.profiles.first?.name == "New Kid")
    }

    @Test func profilesRefreshAfterDeletion() {
        let manager = ProfileManager()
        let profile = Profile(name: "ToDelete", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = makeVM(manager: manager)
        #expect(vm.profiles.count == 1)
        manager.deleteProfile(profile)
        vm.refreshProfiles()
        #expect(vm.profiles.isEmpty)
    }

    @Test func makeProfileDetailViewModelReturnsVM() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = makeVM(manager: manager)
        let detailVM = vm.makeProfileDetailViewModel(for: profile.id)
        #expect(detailVM.state.profileName == "Emma")
    }

    // MARK: - Paging

    @Test func pageSelectedUpdatesNavigationStore() {
        let manager = ProfileManager()
        let a = Profile(name: "A", birthday: testBirthday)
        let b = Profile(name: "B", birthday: testBirthday)
        manager.addProfile(a)
        manager.addProfile(b)
        let vm = makeVM(manager: manager)
        vm.profileSelected(a)

        vm.pageSelected(id: b.id)

        #expect(vm.navigationStore.selectedProfileId == b.id)
    }

    @Test func pageSelectedIgnoresUnknownProfile() {
        let manager = ProfileManager()
        let a = Profile(name: "A", birthday: testBirthday)
        manager.addProfile(a)
        let vm = makeVM(manager: manager)
        vm.profileSelected(a)

        vm.pageSelected(id: UUID())

        #expect(vm.navigationStore.selectedProfileId == a.id)
    }

    // MARK: - Notification scheduler pass-through

    private func makeVM(manager: ProfileManager, scheduler: FakeNotificationScheduler) -> ProfileListViewModel {
        ProfileListViewModel(
            profileManager: manager,
            navigationStore: NavigationStore(),
            makePhotoService: { FakePhotoService() },
            notificationScheduler: scheduler
        )
    }

    @Test func detailEditSheetRemovesNotificationsWithInjectedScheduler() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let scheduler = FakeNotificationScheduler()
        let vm = makeVM(manager: manager, scheduler: scheduler)

        let detailVM = vm.makeProfileDetailViewModel(for: profile.id)
        detailVM.editButtonTapped()
        detailVM.editProfileViewModel?.deleteConfirmed()

        #expect(scheduler.removedProfileIds == [profile.id])
    }

    @Test func detailEditSheetRequestsPermissionAndReschedulesWithInjectedScheduler() async {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let scheduler = FakeNotificationScheduler(permissionGranted: true)
        let vm = makeVM(manager: manager, scheduler: scheduler)

        let detailVM = vm.makeProfileDetailViewModel(for: profile.id)
        detailVM.editButtonTapped()
        let editVM = try? #require(detailVM.editProfileViewModel)
        editVM?.state.brushingReminder.morningEnabled = true
        editVM?.saveButtonTapped()

        // The save starts an unstructured task on the main actor. Let it run.
        for _ in 0..<1_000 where scheduler.rescheduleAllCallCount == 0 {
            await Task.yield()
        }

        #expect(scheduler.permissionRequestCount == 1)
        #expect(scheduler.rescheduleAllCallCount == 1)
    }
}
