//
//  ProfileDetailViewModelTests.swift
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
struct ProfileDetailViewModelTests {
    private let profileID = UUID(-1)

    private func makeManagerWithProfile(
        name: String = "Emma",
        tintColor: ProfileColor = .blue,
        birthday: Date = testNow,
        events: [BrushingEvent] = []
    ) -> (ProfileManager, Profile) {
        let manager = ProfileManager()
        let profile = Profile(id: profileID, name: name, birthday: birthday, tintColor: tintColor)
        manager.addProfile(profile)
        events.forEach { manager.addEvent($0) }
        return (manager, profile)
    }

    @Test func stateReflectsProfile() {
        let (manager, profile) = makeManagerWithProfile(name: "Emma", tintColor: .pink)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.profileName == "Emma")
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
        #expect(vm.state.brushingEventCount == 0)
        #expect(vm.state.todayPrompt?.title == "Brush twice a day")
        #expect(vm.state.todayPrompt?.buttonTitle == "Start Brushing")
    }

    @Test func birthdayStatusMessageIsDerivedFromState() {
        let (manager, profile) = makeManagerWithProfile(birthday: testNow)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.statusMessages.count == 1)
        #expect(vm.state.statusMessages.first?.id == "birthday")
        #expect(vm.state.statusMessages.first?.text == "Happy Birthday, Emma!")
    }

    @Test func editButtonTappedCreatesChildVM() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.editProfileViewModel == nil)
        vm.editButtonTapped()
        #expect(vm.editProfileViewModel != nil)
        #expect(vm.state.activeSheet == .editProfile)
    }

    @Test func tokenBalanceIsHiddenForNewProfile() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.tokenBalance == 0)
        #expect(vm.state.showsTokenBalance == false)
    }

    @Test func tokenBalanceShownAfterBrushing() {
        let event = BrushingEvent(profileID: profileID, timestamp: testNow)
        let (manager, profile) = makeManagerWithProfile(events: [event])
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: 3, reason: .brushSession, timestamp: testNow)
        ])
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.tokenBalance == 3)
        #expect(vm.state.showsTokenBalance == true)
    }

    @Test func brushingCompletedRefreshesState() async throws {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: testNow))
        vm.brushingCompleted()
        try await vm.$activity.load()
        #expect(vm.state.brushingEventCount == 1)
        #expect(vm.todayBrushingEvents.count == 1)
    }

    @Test func previousEventsLimitedToThree() {
        let yesterday = testCalendar.date(byAdding: .day, value: -1, to: testNow)!
        let events = (0..<5).map { i in
            BrushingEvent(profileID: profileID, timestamp: yesterday.addingTimeInterval(Double(-i) * 3600))
        }
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.previousBrushingEvents.count == 3)
    }

    @Test func showsViewAllActivityWhenOnlyTodayEvents() {
        let event = BrushingEvent(profileID: profileID, timestamp: testNow)
        let (manager, profile) = makeManagerWithProfile(events: [event])
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.previousBrushingEvents.isEmpty)
        #expect(vm.state.showsViewAllActivity == true)
    }

    @Test func hidesViewAllActivityWithNoEvents() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.showsViewAllActivity == false)
    }

    @Test func todayEventsAreSeparateFromPrevious() {
        let yesterday = testCalendar.date(byAdding: .day, value: -1, to: testNow)!
        let events = [
            BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-60)),
            BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-120)),
            BrushingEvent(profileID: profileID, timestamp: yesterday)
        ]
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.todayBrushingEvents.count == 2)
        #expect(vm.previousBrushingEvents.count == 1)
    }

    @Test func photoTappedAndDismissed() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        vm.photoTapped(identifier: "photo-123")
        #expect(vm.state.fullscreenPhotoIdentifier == "photo-123")
        vm.fullscreenPhotoDismissed()
        #expect(vm.state.fullscreenPhotoIdentifier == nil)
    }

    @Test func streakStateWithCompletedDays() {
        let cal = testCalendar
        let today = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let events = [
            BrushingEvent(profileID: profileID, timestamp: cal.date(byAdding: .hour, value: -1, to: today)!),
            BrushingEvent(profileID: profileID, timestamp: cal.date(byAdding: .hour, value: -2, to: today)!),
            BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!),
            BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!)
        ]
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.todayBrushCount == 2)
        #expect(vm.state.currentStreak == 2)
        #expect(vm.state.todayPrompt?.title == "Great job continuing your 2-day streak")
        #expect(vm.state.todayPrompt?.buttonTitle == "Brush Again Anyway")
    }

    @Test func streakStateZeroWithNoEvents() {
        let (manager, profile) = makeManagerWithProfile()
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.todayBrushCount == 0)
        #expect(vm.state.currentStreak == 0)
        #expect(vm.state.todayPrompt?.title == "Brush twice a day")
        #expect(vm.state.todayPrompt?.buttonTitle == "Start Brushing")
    }

    @Test func todayPromptEncouragesSecondBrushWhenNoStreakAndOneBrushToday() {
        let events = [BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-300))]
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.todayBrushCount == 1)
        #expect(vm.state.currentStreak == 0)
        #expect(vm.state.todayPrompt?.title == "Brush again today to start a streak")
    }

    @Test func todayPromptEncouragesContinuingActiveStreak() {
        let cal = testCalendar
        let today = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let dayBeforeYesterday = cal.date(byAdding: .day, value: -2, to: today)!
        let events = [
            BrushingEvent(profileID: profileID, timestamp: cal.date(byAdding: .hour, value: -1, to: today)!),
            BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!),
            BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!),
            BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: dayBeforeYesterday)!),
            BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: dayBeforeYesterday)!)
        ]
        let (manager, profile) = makeManagerWithProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.currentStreak == 2)
        #expect(vm.state.todayBrushCount == 1)
        #expect(vm.state.todayPrompt?.title == "Brush to continue your 2-day streak")
    }

    /// The view model calls `onProfileDeleted` in a new task, so the test waits for the call.
    @Test func onProfileDeletedCallbackInvoked() async throws {
        let (manager, profile) = makeManagerWithProfile()
        let (deletions, deletion) = AsyncStream.makeStream(of: Void.self)
        let vm = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService(),
            onProfileDeleted: { deletion.yield() }
        )
        vm.editButtonTapped()
        vm.editProfileViewModel?.deleteConfirmed()
        #expect(vm.state.profileWasDeleted == true)

        try await nextValue(of: deletions)
    }
}

// MARK: - Rewards Shop

@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileDetailViewModelRewardsShopTests {
    @Test func tokensTappedPresentsRewardsShop() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())

        vm.tokensTapped()

        #expect(vm.state.activeSheet == .rewardsShop)
        #expect(vm.rewardsShopViewModel != nil)
    }

    @Test func rewardsShopDismissedClearsSheet() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.tokensTapped()

        vm.rewardsShopViewModel?.doneTapped()

        #expect(vm.state.activeSheet == nil)
        #expect(vm.rewardsShopViewModel == nil)
    }

    @Test func purchaseThroughShopRefreshesParentState() async throws {
        let manager = ProfileManager()
        let cal = testCalendar
        let now = testNow
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        for offset in -3 ... -2 {
            let day = cal.date(byAdding: .day, value: offset, to: now)!
            manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!))
            manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!))
        }
        manager.addLedgerEntries([TokenLedgerEntry(
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost,
            reason: .brushSession,
            timestamp: testNow
        )])
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.currentStreak == 0)
        #expect(vm.state.tokenBalance == RewardItem.streakKeeper.cost)

        vm.tokensTapped()
        let shop = try #require(vm.rewardsShopViewModel)
        shop.itemTapped(.streakKeeper)
        shop.confirmPurchase()
        try await vm.$activity.load()

        #expect(vm.state.currentStreak == 3)
        #expect(vm.state.tokenBalance == 0)
        #expect(vm.state.brushingEventCount == 6)
        #expect(vm.state.streakMilestoneMessage != nil)
    }

    // MARK: - Streak keeper prompt

    private func seedBrokenStreak(_ manager: ProfileManager, profile: Profile, days: Int) {
        let cal = testCalendar
        for offset in -(days + 1) ... -2 {
            let day = cal.date(byAdding: .day, value: offset, to: testNow)!
            manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!))
            manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!))
        }
    }

    @Test func noPromptWithoutBrokenStreak() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.streakKeeperPrompt == nil)
    }

    @Test func promptShownWhenAffordable() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, days: 4)
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 50, reason: .brushSession, timestamp: testNow)])
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())

        let prompt = try #require(vm.state.streakKeeperPrompt)
        #expect(prompt.title == "Your 4-day streak broke")
        #expect(prompt.subtitle == "Yesterday was missed. Use a Streak Keeper (50 tokens) to bring it back to 5 days.")
        #expect(prompt.buttonTitle == "Save Streak")
        #expect(prompt.canAfford)
    }

    @Test func promptShownWhenNotAffordableMentionsShortfall() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, days: 2)
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 30, reason: .brushSession, timestamp: testNow)])
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())

        let prompt = try #require(vm.state.streakKeeperPrompt)
        #expect(prompt.subtitle == "Yesterday was missed. Earn 20 more tokens for a Streak Keeper to bring it back.")
        #expect(prompt.buttonTitle == "View Rewards Shop")
        #expect(prompt.canAfford == false)
    }

    @Test func saveStreakTappedOpensShop() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.saveStreakTapped()
        #expect(vm.state.activeSheet == .rewardsShop)
    }

    @Test func promptClearsAfterPurchase() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        seedBrokenStreak(manager, profile: profile, days: 2)
        manager.addLedgerEntries([TokenLedgerEntry(profileID: profile.id, amount: 50, reason: .brushSession, timestamp: testNow)])
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.streakKeeperPrompt != nil)

        vm.saveStreakTapped()
        let shop = try #require(vm.rewardsShopViewModel)
        shop.itemTapped(.streakKeeper)
        shop.confirmPurchase()
        try await vm.$activity.load()

        #expect(vm.state.streakKeeperPrompt == nil)
        #expect(vm.state.currentStreak == 3)
    }

    /// Writes a backup with two events, removes the events, and returns the backup.
    private func backupWithTwoEvents(
        _ manager: ProfileManager,
        profileID: UUID,
        in directory: TemporaryDirectory
    ) throws -> URL {
        let events = [
            BrushingEvent(profileID: profileID, timestamp: testNow),
            BrushingEvent(profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        ]
        events.forEach { manager.addEvent($0) }
        let package = try DataTransfer.writeBackup(
            of: currentDatabase,
            to: directory.url.appending(path: "Before.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
        events.forEach { manager.deleteEvent($0) }
        return package
    }

    private func restore(_ manager: ProfileManager, _ package: URL, in directory: TemporaryDirectory) throws {
        try DataTransfer.importBackup(
            at: package,
            into: currentDatabase,
            workDir: directory.url.appending(path: "Work"),
            safetyBackupDirectory: directory.url.appending(path: "Safety"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    @Test func restoreReadsTheEventsAgain() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testNow)
        manager.addProfile(profile)
        let package = try backupWithTwoEvents(manager, profileID: profile.id, in: directory)
        let vm = ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        vm.viewAppeared()
        #expect(vm.state.brushingEventCount == 0)

        try restore(manager, package, in: directory)
        try await waitUntil { vm.state.brushingEventCount == 2 }

        #expect(vm.state.brushingEventCount == 2)
    }

}
