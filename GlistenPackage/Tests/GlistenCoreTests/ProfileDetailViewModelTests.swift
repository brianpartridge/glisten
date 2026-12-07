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
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileDetailViewModelTests {
    private let profileID = UUID(-1)

    private func seedProfile(
        name: String = "Emma",
        tintColor: ProfileColor = .blue,
        birthday: Date = testNow,
        events: [BrushingEvent] = []
    ) -> Profile {
        let profile = Profile(id: profileID, name: name, birthday: birthday, tintColor: tintColor)
        insertProfile(profile)
        events.forEach { insertEvent($0) }
        return profile
    }

    @Test func stateReflectsProfile() {
        let profile = seedProfile(name: "Emma", tintColor: .pink)
        let vm = ProfileDetailViewModel(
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
        let profile = seedProfile(birthday: testNow)
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.statusMessages.count == 1)
        #expect(vm.state.statusMessages.first?.id == "birthday")
        #expect(vm.state.statusMessages.first?.text == "Happy Birthday, Emma!")
    }

    @Test func editButtonTappedCreatesChildVM() {
        let profile = seedProfile()
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.editProfileViewModel == nil)
        vm.editButtonTapped()
        #expect(vm.editProfileViewModel != nil)
        #expect(vm.state.activeSheet == .editProfile)
    }

    @Test func tokenBalanceIsHiddenForNewProfile() {
        let profile = seedProfile()
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.tokenBalance == 0)
        #expect(vm.state.showsTokenBalance == false)
    }

    @Test func tokenBalanceShownAfterBrushing() {
        let event = BrushingEvent(id: UUID(-1001), profileID: profileID, timestamp: testNow)
        let profile = seedProfile(events: [event])
        insertLedgerEntries([
            TokenLedgerEntry(id: UUID(-1002), profileID: profile.id, amount: 3, reason: .brushSession, timestamp: testNow)
        ])
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.tokenBalance == 3)
        #expect(vm.state.showsTokenBalance == true)
    }

    @Test func brushingCompletedRefreshesState() async throws {
        let profile = seedProfile()
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        insertEvent(BrushingEvent(id: UUID(-1003), profileID: profile.id, timestamp: testNow))
        vm.brushingCompleted()
        try await vm.$activity.load()
        #expect(vm.state.brushingEventCount == 1)
        #expect(vm.todayBrushingEvents.count == 1)
    }

    @Test func previousEventsLimitedToThree() {
        let yesterday = testCalendar.date(byAdding: .day, value: -1, to: testNow)!
        let events = (0..<5).map { i in
            BrushingEvent(id: testID(site: 1, hour: i), profileID: profileID, timestamp: yesterday.addingTimeInterval(Double(-i) * 3600))
        }
        let profile = seedProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.previousBrushingEvents.count == 3)
    }

    @Test func showsViewAllActivityWhenOnlyTodayEvents() {
        let event = BrushingEvent(id: UUID(-1005), profileID: profileID, timestamp: testNow)
        let profile = seedProfile(events: [event])
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.previousBrushingEvents.isEmpty)
        #expect(vm.state.showsViewAllActivity == true)
    }

    @Test func hidesViewAllActivityWithNoEvents() {
        let profile = seedProfile()
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.showsViewAllActivity == false)
    }

    @Test func todayEventsAreSeparateFromPrevious() {
        let yesterday = testCalendar.date(byAdding: .day, value: -1, to: testNow)!
        let events = [
            BrushingEvent(id: UUID(-1006), profileID: profileID, timestamp: testNow.addingTimeInterval(-60)),
            BrushingEvent(id: UUID(-1007), profileID: profileID, timestamp: testNow.addingTimeInterval(-120)),
            BrushingEvent(id: UUID(-1008), profileID: profileID, timestamp: yesterday)
        ]
        let profile = seedProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.todayBrushingEvents.count == 2)
        #expect(vm.previousBrushingEvents.count == 1)
    }

    @Test func photoTappedAndDismissed() {
        let profile = seedProfile()
        let vm = ProfileDetailViewModel(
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
            BrushingEvent(id: UUID(-1009), profileID: profileID, timestamp: cal.date(byAdding: .hour, value: -1, to: today)!),
            BrushingEvent(id: UUID(-1010), profileID: profileID, timestamp: cal.date(byAdding: .hour, value: -2, to: today)!),
            BrushingEvent(
                id: UUID(-1011),
                profileID: profileID,
                timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!
            ),
            BrushingEvent(
                id: UUID(-1012),
                profileID: profileID,
                timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!
            )
        ]
        let profile = seedProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.todayBrushCount == 2)
        #expect(vm.state.currentStreak == 2)
        #expect(vm.state.todayPrompt?.title == "Great job continuing your 2-day streak")
        #expect(vm.state.todayPrompt?.buttonTitle == "Brush Again Anyway")
    }

    @Test func streakStateZeroWithNoEvents() {
        let profile = seedProfile()
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.todayBrushCount == 0)
        #expect(vm.state.currentStreak == 0)
        #expect(vm.state.todayPrompt?.title == "Brush twice a day")
        #expect(vm.state.todayPrompt?.buttonTitle == "Start Brushing")
    }

    @Test func todayPromptEncouragesSecondBrushWhenNoStreakAndOneBrushToday() {
        let events = [BrushingEvent(id: UUID(-1013), profileID: profileID, timestamp: testNow.addingTimeInterval(-300))]
        let profile = seedProfile(events: events)
        let vm = ProfileDetailViewModel(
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
            BrushingEvent(id: UUID(-1014), profileID: profileID, timestamp: cal.date(byAdding: .hour, value: -1, to: today)!),
            BrushingEvent(
                id: UUID(-1015),
                profileID: profileID,
                timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!
            ),
            BrushingEvent(
                id: UUID(-1016),
                profileID: profileID,
                timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!
            ),
            BrushingEvent(
                id: UUID(-1017),
                profileID: profileID,
                timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: dayBeforeYesterday)!
            ),
            BrushingEvent(
                id: UUID(-1018),
                profileID: profileID,
                timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: dayBeforeYesterday)!
            )
        ]
        let profile = seedProfile(events: events)
        let vm = ProfileDetailViewModel(
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        #expect(vm.state.currentStreak == 2)
        #expect(vm.state.todayBrushCount == 1)
        #expect(vm.state.todayPrompt?.title == "Brush to continue your 2-day streak")
    }

    /// The view model calls `onProfileDeleted` in a new task, so the test waits for the call.
    @Test func onProfileDeletedCallbackInvoked() async throws {
        let profile = seedProfile()
        let (deletions, deletion) = AsyncStream.makeStream(of: Void.self)
        let vm = ProfileDetailViewModel(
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
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileDetailViewModelRewardsShopTests {
    @Test func tokensTappedPresentsRewardsShop() {
        let profile = Profile(id: UUID(-1019), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())

        vm.tokensTapped()

        #expect(vm.state.activeSheet == .rewardsShop)
        #expect(vm.rewardsShopViewModel != nil)
    }

    @Test func rewardsShopDismissedClearsSheet() {
        let profile = Profile(id: UUID(-1020), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
        vm.tokensTapped()

        vm.rewardsShopViewModel?.doneTapped()

        #expect(vm.state.activeSheet == nil)
        #expect(vm.rewardsShopViewModel == nil)
    }

    @Test func purchaseThroughShopRefreshesParentState() async throws {
        let cal = testCalendar
        let now = testNow
        let profile = Profile(id: UUID(-1021), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        for offset in -3 ... -2 {
            let day = cal.date(byAdding: .day, value: offset, to: now)!
            insertEvent(BrushingEvent(
                id: testID(site: 2, day: offset, hour: 8),
                profileID: profile.id,
                timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
            ))
            insertEvent(BrushingEvent(
                id: testID(site: 2, day: offset, hour: 20),
                profileID: profile.id,
                timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
            ))
        }
        insertLedgerEntries([TokenLedgerEntry(
            id: UUID(-1024),
            profileID: profile.id,
            amount: RewardItem.streakKeeper.cost,
            reason: .brushSession,
            timestamp: testNow
        )])
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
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

    private func seedBrokenStreak(profile: Profile, days: Int) {
        let cal = testCalendar
        for offset in -(days + 1) ... -2 {
            let day = cal.date(byAdding: .day, value: offset, to: testNow)!
            insertEvent(BrushingEvent(
                id: testID(site: 3, day: offset, hour: 8),
                profileID: profile.id,
                timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
            ))
            insertEvent(BrushingEvent(
                id: testID(site: 3, day: offset, hour: 20),
                profileID: profile.id,
                timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
            ))
        }
    }

    @Test func noPromptWithoutBrokenStreak() {
        let profile = Profile(id: UUID(-1027), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.streakKeeperPrompt == nil)
    }

    @Test func promptShownWhenAffordable() throws {
        let profile = Profile(id: UUID(-1028), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(profile: profile, days: 4)
        insertLedgerEntries([TokenLedgerEntry(
            id: UUID(-1029),
            profileID: profile.id,
            amount: 50,
            reason: .brushSession,
            timestamp: testNow
        )])
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())

        let prompt = try #require(vm.state.streakKeeperPrompt)
        #expect(prompt.title == "Your 4-day streak broke")
        #expect(prompt.subtitle == "Yesterday was missed. Use a Streak Keeper (50 tokens) to bring it back to 5 days.")
        #expect(prompt.buttonTitle == "Save Streak")
        #expect(prompt.canAfford)
    }

    @Test func promptShownWhenNotAffordableMentionsShortfall() throws {
        let profile = Profile(id: UUID(-1030), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(profile: profile, days: 2)
        insertLedgerEntries([TokenLedgerEntry(
            id: UUID(-1031),
            profileID: profile.id,
            amount: 30,
            reason: .brushSession,
            timestamp: testNow
        )])
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())

        let prompt = try #require(vm.state.streakKeeperPrompt)
        #expect(prompt.subtitle == "Yesterday was missed. Earn 20 more tokens for a Streak Keeper to bring it back.")
        #expect(prompt.buttonTitle == "View Rewards Shop")
        #expect(prompt.canAfford == false)
    }

    @Test func saveStreakTappedOpensShop() {
        let profile = Profile(id: UUID(-1032), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
        vm.saveStreakTapped()
        #expect(vm.state.activeSheet == .rewardsShop)
    }

    @Test func promptClearsAfterPurchase() async throws {
        let profile = Profile(id: UUID(-1033), name: "Emma", birthday: testBirthday)
        insertProfile(profile)
        seedBrokenStreak(profile: profile, days: 2)
        insertLedgerEntries([TokenLedgerEntry(
            id: UUID(-1034),
            profileID: profile.id,
            amount: 50,
            reason: .brushSession,
            timestamp: testNow
        )])
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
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
        profileID: UUID,
        in directory: TemporaryDirectory
    ) throws -> URL {
        let events = [
            BrushingEvent(id: UUID(-1035), profileID: profileID, timestamp: testNow),
            BrushingEvent(id: UUID(-1036), profileID: profileID, timestamp: testNow.addingTimeInterval(-3600))
        ]
        events.forEach { insertEvent($0) }
        let package = try DataTransfer.writeBackup(
            of: currentDatabase,
            to: directory.url.appending(path: "Before.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
        events.forEach { deleteEvent($0) }
        return package
    }

    private func restore(_ package: URL, in directory: TemporaryDirectory) throws {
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
        let profile = Profile(id: UUID(-1037), name: "Emma", birthday: testNow)
        insertProfile(profile)
        let package = try backupWithTwoEvents(profileID: profile.id, in: directory)
        let vm = ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
        #expect(vm.state.brushingEventCount == 0)

        try restore(package, in: directory)
        try await waitUntil { vm.state.brushingEventCount == 2 }

        #expect(vm.state.brushingEventCount == 2)
    }

}
