//
//  ProfileListViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Synchronization
import Dependencies
import DependenciesTestSupport
import SQLiteData
@testable import GlistenCore

@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileListViewModelTests {

    private func makeVM() -> ProfileListViewModel {
        return ProfileListViewModel(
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
        let profile = Profile(id: UUID(-1001), name: "Emma", birthday: testBirthday)
        vm.profileSelected(profile)
        #expect(vm.navigationStore.selectedProfileId == profile.id)
    }

    @Test func navigateToProfileReplacesSelectedProfile() async throws {
        let firstProfile = Profile(id: UUID(-1002), name: "Emma", birthday: testBirthday)
        let secondProfile = Profile(id: UUID(-1003), name: "Liam", birthday: testBirthday)
        insertProfile(firstProfile)
        insertProfile(secondProfile)
        let vm = makeVM()
        // The first fetch value can come after the init on a busy CI machine.
        try await vm.$profiles.load()
        vm.navigateToProfile(id: firstProfile.id)
        #expect(vm.navigationStore.selectedProfileId == firstProfile.id)
        vm.navigateToProfile(id: secondProfile.id)
        #expect(vm.navigationStore.selectedProfileId == secondProfile.id)
    }

    /// The fetch updates after the commit, so the test waits for the new value.
    @Test func profilesRefreshAfterCreation() async throws {
        let vm = makeVM()
        #expect(vm.profiles.isEmpty)
        insertProfile(Profile(id: UUID(-1004), name: "New Kid", birthday: testBirthday))
        try await waitUntil { vm.profiles.count == 1 }
        #expect(vm.profiles.count == 1)
        #expect(vm.profiles.first?.name == "New Kid")
    }

    @Test func profilesRefreshAfterDeletion() async throws {
        let profile = Profile(id: UUID(-1005), name: "ToDelete", birthday: testBirthday)
        insertProfile(profile)
        let vm = makeVM()
        // The first fetch value can come after the init on a busy CI machine.
        try await vm.$profiles.load()
        #expect(vm.profiles.count == 1)
        deleteProfile(profile)
        try await waitUntil { vm.profiles.isEmpty }
        #expect(vm.profiles.isEmpty)
    }

    @Test func makeProfileDetailViewModelReturnsVM() {
        let profile = Profile(id: UUID(-1006), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = makeVM()
        let detailVM = vm.makeProfileDetailViewModel(for: profile.id)
        #expect(detailVM.state.profileName == "Emma")
    }

    // MARK: - Rows

    @Test func rowsShowEachProfileAtInit() {
        let profile = Profile(id: UUID(-1007), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = makeVM()
        #expect(vm.rows == [.init(profile: profile, currentStreak: 0, brushCount: 0)])
    }

    @Test func rowsUpdateAfterBrushWithoutProfileChange() async throws {
        let profile = Profile(id: UUID(-1008), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = makeVM()
        let profilesBefore = allProfiles()

        for day in [-2, -1] {
            insertEvent(BrushingEvent(id: testID(site: 1, day: day, hour: 8), profileID: profile.id, timestamp: .testDay(day, hour: 8)))
            insertEvent(BrushingEvent(id: testID(site: 1, day: day, hour: 20), profileID: profile.id, timestamp: .testDay(day, hour: 20)))
        }
        try await vm.$rowsData.load()

        #expect(allProfiles() == profilesBefore)
        let row = try #require(vm.rows.first)
        #expect(row.brushCount == 4)
        #expect(row.currentStreak == 2)
        #expect(row.showsStreak)
    }

    @Test func rowsUpdateAfterEventDelete() async throws {
        let profile = Profile(id: UUID(-1011), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let events = [-2, -1].flatMap { day in
            [8, 20].map { BrushingEvent(
                id: testID(site: 2, day: day, hour: $0),
                profileID: profile.id,
                timestamp: .testDay(day, hour: $0)
            ) }
        }
        for event in events {
            insertEvent(event)
        }
        let vm = makeVM()
        #expect(vm.rows.first?.currentStreak == 2)

        let last = try #require(events.last)
        deleteEvent(last)
        try await vm.$rowsData.load()

        let row = try #require(vm.rows.first)
        #expect(row.brushCount == 3)
        #expect(row.currentStreak == 0)
        #expect(!row.showsStreak)
    }

    /// The rows update with no call to `load()`. This is the path that a view uses.
    @Test func rowsObserveBrushFromAnotherWriter() async throws {
        let profile = Profile(id: UUID(-1013), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = makeVM()
        #expect(vm.rows.first?.brushCount == 0)

        @Dependency(\.defaultDatabase) var database
        try await database.write { db in
            try BrushingEvent.insert {
                ($0.id, $0.profileID, $0.timestamp)
            } values: {
                (UUID(-1), profile.id, Date.testDay(-1))
            }
            .execute(db)
        }

        try await waitUntil { vm.rows.first?.brushCount == 1 }
        #expect(vm.rows.first?.brushCount == 1)
    }

    @Test func rowsKeepProfileOrderAndGroupEventsByProfile() {
        let a = Profile(id: UUID(-1014), name: "A", birthday: testBirthday)
        let b = Profile(id: UUID(-1015), name: "B", birthday: testBirthday)
        let events = [
            BrushingEvent(id: UUID(-1016), profileID: b.id, timestamp: .testDay(0, hour: 8)),
            BrushingEvent(id: UUID(-1017), profileID: b.id, timestamp: .testDay(0, hour: 9)),
            BrushingEvent(id: UUID(-1018), profileID: a.id, timestamp: .testDay(-1, hour: 8))
        ]
        let rows = ProfileListViewModel.rows(profiles: [a, b], events: events, now: testNow, calendar: testCalendar)
        #expect(rows == [
            .init(profile: a, currentStreak: 0, brushCount: 1),
            .init(profile: b, currentStreak: 1, brushCount: 2)
        ])
    }

    // MARK: - Paging

    @Test func pageSelectedUpdatesNavigationStore() async throws {
        let a = Profile(id: UUID(-1019), name: "A", birthday: testBirthday)
        let b = Profile(id: UUID(-1020), name: "B", birthday: testBirthday)
        insertProfile(a)
        insertProfile(b)
        let vm = makeVM()
        // The first fetch value can come after the init on a busy CI machine.
        try await vm.$profiles.load()
        vm.profileSelected(a)

        vm.pageSelected(id: b.id)

        #expect(vm.navigationStore.selectedProfileId == b.id)
    }

    @Test func pageSelectedIgnoresUnknownProfile() {
        let a = Profile(id: UUID(-1021), name: "A", birthday: testBirthday)
        insertProfile(a)
        let vm = makeVM()
        vm.profileSelected(a)

        vm.pageSelected(id: UUID(-1))

        #expect(vm.navigationStore.selectedProfileId == a.id)
    }

    // MARK: - Notification scheduler pass-through

    private func makeVM(scheduler: FakeNotificationScheduler) -> ProfileListViewModel {
        ProfileListViewModel(
            navigationStore: NavigationStore(),
            makePhotoService: { FakePhotoService() },
            notificationScheduler: scheduler
        )
    }

    @Test func detailEditSheetRemovesNotificationsWithInjectedScheduler() {
        let profile = Profile(id: UUID(-1022), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let scheduler = FakeNotificationScheduler()
        let vm = makeVM(scheduler: scheduler)

        let detailVM = vm.makeProfileDetailViewModel(for: profile.id)
        detailVM.editButtonTapped()
        detailVM.editProfileViewModel?.deleteConfirmed()

        #expect(scheduler.removedProfileIds == [profile.id])
    }

    @Test func detailEditSheetRequestsPermissionAndReschedulesWithInjectedScheduler() async throws {
        let profile = Profile(id: UUID(-1023), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let scheduler = FakeNotificationScheduler(permissionGranted: true)
        let vm = makeVM(scheduler: scheduler)

        let detailVM = vm.makeProfileDetailViewModel(for: profile.id)
        detailVM.editButtonTapped()
        let editVM = try? #require(detailVM.editProfileViewModel)
        editVM?.state.brushingReminder.morningEnabled = true
        await editVM?.saveButtonTapped()

        // The save starts an unstructured task on the main actor. Wait for its reschedule.
        try await waitUntil { scheduler.rescheduleAllCallCount == 1 }

        #expect(scheduler.permissionRequestCount == 1)
        #expect(scheduler.rescheduleAllCallCount == 1)
    }
}

/// The picker rows are cached. A refresh on a new day must compute them again.
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileListViewModelRowsCacheTests {
    private final class MovableDate: Sendable {
        private let value: Mutex<Date>
        init(_ date: Date) { value = Mutex(date) }
        var now: Date { value.withLock { $0 } }
        func set(_ date: Date) { value.withLock { $0 = date } }
    }

    private func makeViewModel(
        date: MovableDate,
        signal: ControlledRefreshSignal
    ) -> ProfileListViewModel {
        withDependencies {
            $0.date = DateGenerator { date.now }
            $0.refreshSignal = signal.dependency
        } operation: {
            ProfileListViewModel(
                navigationStore: NavigationStore(),
                makePhotoService: { FakePhotoService() }
            )
        }
    }

    /// Adds a profile with two brushes on each day of the range.
    private func makeProfile(brushedOn days: ClosedRange<Int>) -> Profile {
        let profile = Profile(id: UUID(-1024), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        for day in days {
            for hour in [8, 20] {
                insertEvent(BrushingEvent(
                    id: testID(site: 3, day: day, hour: hour),
                    profileID: profile.id,
                    timestamp: .testDay(day, hour: hour)
                ))
            }
        }
        return profile
    }

    /// Runs `task()` as the view does, and waits until its listener can get a signal. The
    /// caller cancels the task.
    private func startTask(
        _ vm: ProfileListViewModel,
        signal: ControlledRefreshSignal
    ) async throws -> Task<Void, Never> {
        let task = Task { await vm.task() }
        try await nextValue(of: signal.starts)
        return task
    }

    /// The list goes away when the pager is pushed, and SwiftUI cancels its task. When the
    /// list shows again, `task()` sets the "now" of the rows first.
    @Test func taskOnANewDayComputesTheRowsAgain() async throws {
        _ = makeProfile(brushedOn: -1 ... -1)
        let date = MovableDate(.testDay(0, hour: 7))
        let signal = ControlledRefreshSignal()
        let vm = makeViewModel(date: date, signal: signal)
        #expect(try #require(vm.rows.first).currentStreak == 1)

        // A later time on the same day keeps the streak.
        date.set(.testDay(0, hour: 19))
        let first = try await startTask(vm, signal: signal)
        #expect(try #require(vm.rows.first).currentStreak == 1)
        first.cancel()
        try await waitForEnd(of: first)

        // Two days later the streak is broken, but only after a refresh.
        date.set(.testDay(2, hour: 7))
        #expect(try #require(vm.rows.first).currentStreak == 1)
        let second = try await startTask(vm, signal: signal)
        defer { second.cancel() }
        try await waitUntil { vm.rows.first?.currentStreak == 0 }
        #expect(try #require(vm.rows.first).currentStreak == 0)
    }

    /// The view path: after midnight, one signal moves the rows to the new day, with no
    /// database change and no `load()`.
    @Test func aSignalAfterMidnightUpdatesTheRows() async throws {
        _ = makeProfile(brushedOn: -1 ... 0)
        let date = MovableDate(.testDay(0, hour: 21))
        let signal = ControlledRefreshSignal()
        let vm = makeViewModel(date: date, signal: signal)
        let task = try await startTask(vm, signal: signal)
        defer { task.cancel() }
        #expect(try #require(vm.rows.first).currentStreak == 2)

        date.set(.testDay(2, hour: 0) + 60)
        signal.send()
        try await waitUntil { vm.rows.first?.currentStreak == 0 }
        #expect(try #require(vm.rows.first).currentStreak == 0)
        #expect(try #require(vm.rows.first).brushCount == 4)
    }

    /// SwiftUI cancels the task when the view goes away. The listener then ends.
    @Test func aCancelEndsTheListener() async throws {
        let signal = ControlledRefreshSignal()
        let vm = makeViewModel(date: MovableDate(.testDay(0, hour: 7)), signal: signal)
        let task = try await startTask(vm, signal: signal)
        #expect(signal.listenerCount == 1)

        task.cancel()
        try await waitForEnd(of: task)
        try await nextValue(of: signal.terminations)

        #expect(signal.terminationCount == 1)
    }
}

@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileListViewModelRowTapTests {
    @Test func aTapOnARowSelectsItsProfile() throws {
        let profile = Profile(id: UUID(-1026), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        insertProfile(Profile(id: UUID(-1027), name: "Liam", birthday: testBirthday))
        let vm = ProfileListViewModel(navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
        let row = try #require(vm.rows.first { $0.profile.id == profile.id })
        vm.rowTapped(row)
        #expect(vm.navigationStore.selectedProfileId == profile.id)
    }

    /// A row can still show after its profile is gone from `profiles`. The test loads `profiles`
    /// again after the delete, so the tap sees the new list.
    @Test func aTapOnARowOfADeletedProfileDoesNothing() async throws {
        let profile = Profile(id: UUID(-1028), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        insertProfile(Profile(id: UUID(-1029), name: "Liam", birthday: testBirthday))
        let vm = ProfileListViewModel(navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
        let staleRow = try #require(vm.rows.first { $0.profile.id == profile.id })
        deleteProfile(profile)
        try await vm.$profiles.load()
        vm.rowTapped(staleRow)
        #expect(vm.navigationStore.selectedProfileId == nil)
    }
}

// MARK: - Create

@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileListCreateTests {
    private func makeVM(scheduler: FakeNotificationScheduler = FakeNotificationScheduler()) -> ProfileListViewModel {
        ProfileListViewModel(
            navigationStore: NavigationStore(),
            makePhotoService: { FakePhotoService() },
            notificationScheduler: scheduler
        )
    }

    /// Fills in the create sheet and saves it.
    private func createProfile(in vm: ProfileListViewModel, name: String, morningReminder: Bool = false) async throws {
        vm.addProfileButtonTapped()
        let creation = try #require(vm.profileCreationViewModel)
        creation.state.name = name
        creation.imageSelected(Data([1]))
        creation.state.brushingReminder.morningEnabled = morningReminder
        await creation.saveButtonTapped()
    }

    /// The list loads its profiles again before it selects the new profile, so the pager has a
    /// page for it when the selection changes.
    @Test func createSheetSaveSelectsTheNewProfile() async throws {
        let vm = makeVM()
        try await createProfile(in: vm, name: "New Kid")

        let created = try #require(allProfiles().first)
        #expect(vm.profiles.map(\.id) == [created.id])
        #expect(vm.navigationStore.selectedProfileId == created.id)
        #expect(vm.state.activeSheet == nil)
    }

    /// The reschedule after a create reads the profiles after the write, so it has the new one.
    @Test func createSheetReschedulesWithTheNewProfile() async throws {
        let existing = Profile(id: UUID(-1), name: "Emma", birthday: testBirthday)
        insertProfile(existing)
        let scheduler = FakeNotificationScheduler(permissionGranted: true)
        let vm = makeVM(scheduler: scheduler)

        try await createProfile(in: vm, name: "New Kid", morningReminder: true)

        // The save starts an unstructured task on the main actor. Wait for its reschedule.
        try await waitUntil { scheduler.rescheduleAllCallCount == 1 }
        #expect(scheduler.rescheduledProfileIds == allProfiles().map(\.id))
        #expect(scheduler.rescheduledProfileIds.count == 2)
    }
}

// MARK: - First appearance

/// The app makes the list view model one time, before onboarding ends. A profile from iCloud
/// sync can arrive after the init, so the first appearance selects the only profile.
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileListViewModelFirstAppearanceTests {
    private func makeVM() -> ProfileListViewModel {
        ProfileListViewModel(navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
    }

    @Test func aSingleProfileThatArrivesAfterTheInitIsSelected() async {
        let vm = makeVM()
        let profile = Profile(id: UUID(-1), name: "Emma", birthday: testBirthday)
        insertProfile(profile)

        await vm.task()

        #expect(vm.navigationStore.selectedProfileId == profile.id)
    }

    @Test func aDeepLinkSelectionStays() async {
        let vm = makeVM()
        insertProfile(Profile(id: UUID(-1), name: "Emma", birthday: testBirthday))
        vm.navigationStore.navigateToProfile(id: UUID(-2))

        await vm.task()

        #expect(vm.navigationStore.selectedProfileId == UUID(-2))
    }

    @Test func twoProfilesSelectNothing() async {
        let vm = makeVM()
        insertProfile(Profile(id: UUID(-1), name: "Emma", birthday: testBirthday))
        insertProfile(Profile(id: UUID(-2), name: "Liam", birthday: testBirthday))

        await vm.task()

        #expect(vm.navigationStore.selectedProfileId == nil)
    }

    /// The user goes back to the list. A later appearance does not open the profile again.
    @Test func onlyTheFirstAppearanceSelects() async {
        let profile = Profile(id: UUID(-1), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = makeVM()
        await vm.task()
        vm.navigationStore.clearNavigation()

        await vm.task()

        #expect(vm.navigationStore.selectedProfileId == nil)
    }
}
