//
//  DebugMenuViewModelTests.swift
//  GlistenTests
//

#if DEBUG_MENU
import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

struct DebugMenuCalculationsTests {
    @Test func versionTextShowsVersionAndBuild() {
        #expect(DebugMenuCalculations.versionText(version: "1.0", build: "42") == "v1.0 (42)")
    }

    @Test func versionTextShowsAQuestionMarkForAMissingValue() {
        #expect(DebugMenuCalculations.versionText(version: nil, build: nil) == "v? (?)")
    }

    @Test(arguments: [
        (1.0, "1 second"),
        (5.0, "5 seconds"),
        (30.0, "30 seconds"),
        (60.0, "1 minute"),
        (90.0, "90 seconds"),
        (120.0, "2 minutes")
    ])
    func durationText(duration: TimeInterval, expected: String) {
        #expect(DebugMenuCalculations.durationText(duration) == expected)
    }

    @Test(arguments: [
        (5.0 as TimeInterval?, "5s"),
        (30.0, "30s"),
        (120.0, "2m"),
        (nil, "Default")
    ])
    func durationChoiceText(duration: TimeInterval?, expected: String) {
        #expect(DebugMenuCalculations.durationChoiceText(duration) == expected)
    }
}

@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct DebugMenuViewModelTests {
    private func makeViewModel(
        manager: ProfileManager,
        navigationStore: NavigationStore = NavigationStore(),
        scheduler: FakeNotificationScheduler = FakeNotificationScheduler(),
        onDismiss: @escaping () -> Void = {}
    ) -> DebugMenuViewModel {
        DebugMenuViewModel(
            profileManager: manager,
            navigationStore: navigationStore,
            notificationScheduler: scheduler,
            appVersion: "1.0",
            buildNumber: "7",
            dismiss: onDismiss
        )
    }

    private func makeManagerWithProfile() -> (ProfileManager, Profile) {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        return (manager, profile)
    }

    @Test func showsVersionAndProfiles() throws {
        let (manager, profile) = makeManagerWithProfile()
        let viewModel = makeViewModel(manager: manager)

        #expect(viewModel.state.versionText == "v1.0 (7)")
        #expect(viewModel.profiles == [.init(id: profile.id, name: "Emma")])
        #expect(viewModel.state.brushingDurationOptions == [5, 10, 30, nil])
    }

    @Test func defaultIsSelectedWhenNoDurationIsStored() {
        let viewModel = makeViewModel(manager: ProfileManager())

        #expect(viewModel.state.brushingDuration == nil)
        #expect(viewModel.state.defaultBrushingDuration == BrushingActivityViewModel.defaultBrushingDuration)
        #expect(BrushingDurationOverride().value == nil)
    }

    @Test(.dependencies { $0.keyValueStore = FakeKeyValueStore() })
    func selectingDefaultRemovesTheStoredValue() throws {
        @Dependency(\.keyValueStore) var keyValueStore
        let store = try #require(keyValueStore as? FakeKeyValueStore)
        let viewModel = makeViewModel(manager: ProfileManager())
        viewModel.brushingDurationSelected(10)

        viewModel.brushingDurationSelected(nil)

        #expect(viewModel.state.brushingDuration == nil)
        #expect(BrushingDurationOverride().value == nil)
        #expect(store.keys.isEmpty)
        #expect(makeViewModel(manager: ProfileManager()).state.brushingDuration == nil)
    }

    @Test func brushingDurationSelectedStoresTheValue() {
        let viewModel = makeViewModel(manager: ProfileManager())

        viewModel.brushingDurationSelected(30)

        #expect(viewModel.state.brushingDuration == 30)
        #expect(BrushingDurationOverride().value == 30)
        // A new view model reads the stored value.
        #expect(makeViewModel(manager: ProfileManager()).state.brushingDuration == 30)
    }

    @Test func legacyControlsAreSelectedWhenNoStyleIsStored() {
        let viewModel = makeViewModel(manager: ProfileManager())

        #expect(viewModel.state.brushingControlStyle == .legacy)
        #expect(viewModel.state.brushingControlStyleOptions == [.legacy, .floating])
        #expect(BrushingControlStyleOverride().value == .legacy)
    }

    @Test(.dependencies { $0.keyValueStore = FakeKeyValueStore() })
    func brushingControlStyleSelectedStoresTheValue() throws {
        @Dependency(\.keyValueStore) var keyValueStore
        let store = try #require(keyValueStore as? FakeKeyValueStore)
        let viewModel = makeViewModel(manager: ProfileManager())

        viewModel.brushingControlStyleSelected(.floating)

        #expect(viewModel.state.brushingControlStyle == .floating)
        #expect(BrushingControlStyleOverride().value == .floating)
        // A new view model reads the stored value.
        #expect(makeViewModel(manager: ProfileManager()).state.brushingControlStyle == .floating)

        viewModel.brushingControlStyleSelected(.legacy)

        #expect(viewModel.state.brushingControlStyle == .legacy)
        #expect(BrushingControlStyleOverride().value == .legacy)
        #expect(store.keys.isEmpty)
    }

    @Test func duplicateProfileCopiesTheProfileAndItsEvents() async throws {
        let (manager, profile) = makeManagerWithProfile()
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: .testDay(-1), photoLocalIdentifier: "photo",
            photoCloudIdentifier: "cloud-photo"
        ))
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: .testDay(-2), isStreakKeeper: true))
        let viewModel = makeViewModel(manager: manager)

        viewModel.duplicateProfileButtonTapped(id: profile.id)

        try #require(manager.profiles.count == 2)
        let copy = try #require(manager.profiles.first { $0.id != profile.id })
        #expect(copy.name == "Emma COPY")
        let events = manager.events(for: copy.id)
        #expect(events.count == 2)
        #expect(events.contains { $0.photoLocalIdentifier == "photo" && $0.photoCloudIdentifier == "cloud-photo" })
        #expect(events.contains { $0.isStreakKeeper })
        try await viewModel.$profiles.load()
        #expect(viewModel.profiles.map(\.name).sorted() == ["Emma", "Emma COPY"])
        #expect(viewModel.state.statusMessage == "Added Emma COPY.")
    }

    @Test func duplicateProfileCopiesTheAlbumEntriesWithNewIDs() throws {
        let (manager, profile) = makeManagerWithProfile()
        let source = ProfileAlbumSelection(
            id: UUID(-30),
            profileID: profile.id,
            localIdentifier: "album-1",
            cloudIdentifier: "cloud-1",
            createdAt: testNow
        )
        try currentDatabase.write { db in try ProfileAlbumSelection.insert { source }.execute(db) }
        let viewModel = makeViewModel(manager: manager)

        viewModel.duplicateProfileButtonTapped(id: profile.id)

        let copy = try #require(manager.profiles.first { $0.id != profile.id })
        let copied = try currentDatabase.read { db in try ProfileAlbumSelection.forProfile(copy.id).fetchAll(db) }
        let entry = try #require(copied.first)
        #expect(copied.count == 1)
        #expect(entry.id != source.id)
        #expect(entry.localIdentifier == "album-1")
        #expect(entry.cloudIdentifier == "cloud-1")
        #expect(entry.createdAt == testNow)
    }

    /// The copy is one transaction, so a failed event insert leaves no copy of the profile.
    @Test func duplicateProfileWritesNothingWhenAnEventInsertFails() throws {
        let (manager, profile) = makeManagerWithProfile()
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: .testDay(-1)))
        let viewModel = makeViewModel(manager: manager)
        try currentDatabase.write { db in
            try #sql("""
                CREATE TEMP TRIGGER "failEventInsert" BEFORE INSERT ON "brushingEvents"
                BEGIN
                    SELECT RAISE(ABORT, 'test: event insert fails');
                END
                """).execute(db)
        }

        viewModel.duplicateProfileButtonTapped(id: profile.id)

        #expect(manager.profiles.map(\.id) == [profile.id])
        #expect(try currentDatabase.read { db in try Profile.fetchCount(db) } == 1)
        #expect(viewModel.state.statusMessage == "The copy of Emma failed.")
    }

    /// A profile from another writer, for example iCloud sync, shows with no call to `load()`.
    @Test func profilesObserveAnInsertFromAnotherWriter() async throws {
        let viewModel = makeViewModel(manager: ProfileManager())
        #expect(viewModel.profiles.isEmpty)
        let profile = Profile(name: "Ada", birthday: testBirthday)

        ProfileManager().addProfile(profile)

        try await waitUntil { !viewModel.profiles.isEmpty }
        #expect(viewModel.profiles == [.init(id: profile.id, name: "Ada")])
    }

    @Test func profilesUpdateAfterADelete() async throws {
        let (manager, profile) = makeManagerWithProfile()
        let viewModel = makeViewModel(manager: manager)
        #expect(viewModel.profiles.count == 1)

        manager.deleteProfile(profile)
        try await viewModel.$profiles.load()

        #expect(viewModel.profiles.isEmpty)
    }

    @Test func duplicateProfileDoesNothingForAMissingProfile() {
        let (manager, _) = makeManagerWithProfile()
        let viewModel = makeViewModel(manager: manager)

        viewModel.duplicateProfileButtonTapped(id: UUID(-1))

        #expect(manager.profiles.count == 1)
        #expect(viewModel.state.statusMessage == nil)
    }

    @Test func testNotificationUsesTheInjectedScheduler() async {
        let (manager, profile) = makeManagerWithProfile()
        let scheduler = FakeNotificationScheduler()
        let viewModel = makeViewModel(manager: manager, scheduler: scheduler)

        await viewModel.testNotificationButtonTapped(id: profile.id)

        #expect(scheduler.testNotifications.count == 1)
        #expect(scheduler.testNotifications.first?.profileId == profile.id)
        #expect(scheduler.testNotifications.first?.profileName == "Emma")
        #expect(viewModel.state.statusMessage == "A notification for Emma fires in 3 seconds.")
    }

    @Test(arguments: [
        (TestNotificationResult.permissionDenied, "Notifications are not allowed. Turn them on in Settings."),
        (.failed("Oops"), "The notification for Emma failed: Oops")
    ])
    func testNotificationReportsAFailure(result: TestNotificationResult, expected: String) async {
        let (manager, profile) = makeManagerWithProfile()
        let scheduler = FakeNotificationScheduler()
        scheduler.testNotificationResult = result
        let viewModel = makeViewModel(manager: manager, scheduler: scheduler)

        await viewModel.testNotificationButtonTapped(id: profile.id)

        #expect(viewModel.state.statusMessage == expected)
    }

    @Test func swipingTheTransferSheetDownRunsTheCleanup() {
        let manager = ProfileManager()
        let navigationStore = NavigationStore()
        navigationStore.navigateToProfile(id: UUID(-1))
        let viewModel = makeViewModel(manager: manager, navigationStore: navigationStore)
        viewModel.exportImportButtonTapped()

        viewModel.transferSheetDismissed()

        #expect(viewModel.state.activeSheet == nil)
        #expect(viewModel.profileTransferViewModel == nil)
        #expect(navigationStore.selectedProfileId == nil)
    }

    @Test func testNotificationDoesNothingForAMissingProfile() async {
        let (manager, _) = makeManagerWithProfile()
        let scheduler = FakeNotificationScheduler()
        let viewModel = makeViewModel(manager: manager, scheduler: scheduler)

        await viewModel.testNotificationButtonTapped(id: UUID(-1))

        #expect(scheduler.testNotifications.isEmpty)
    }

    @Test func exportImportOpensTheTransferSheet() {
        let viewModel = makeViewModel(manager: ProfileManager())

        viewModel.exportImportButtonTapped()

        #expect(viewModel.state.activeSheet == .transfer)
        #expect(viewModel.profileTransferViewModel != nil)
    }

    @Test func closingTheTransferSheetKeepsAProfileThatStillExists() throws {
        let (manager, profile) = makeManagerWithProfile()
        let navigationStore = NavigationStore()
        navigationStore.navigateToProfile(id: profile.id)
        let viewModel = makeViewModel(manager: manager, navigationStore: navigationStore)
        viewModel.exportImportButtonTapped()

        try #require(viewModel.profileTransferViewModel).doneButtonTapped()

        #expect(viewModel.state.activeSheet == nil)
        #expect(viewModel.profileTransferViewModel == nil)
        #expect(navigationStore.selectedProfileId == profile.id)
    }

    @Test func closingTheTransferSheetLeavesAProfileThatIsGone() throws {
        let manager = ProfileManager()
        let navigationStore = NavigationStore()
        navigationStore.navigateToProfile(id: UUID(-1))
        let viewModel = makeViewModel(manager: manager, navigationStore: navigationStore)
        viewModel.exportImportButtonTapped()

        try #require(viewModel.profileTransferViewModel).doneButtonTapped()

        #expect(navigationStore.selectedProfileId == nil)
    }

    @Test func doneCallsDismiss() {
        var dismissCount = 0
        let viewModel = makeViewModel(manager: ProfileManager(), onDismiss: { dismissCount += 1 })

        viewModel.doneButtonTapped()

        #expect(dismissCount == 1)
    }
}
#endif
