//
//  StreakMilestoneRecordTests.swift
//  GlistenTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Synchronization
import Testing
@testable import GlistenCore

// MARK: - Helpers

/// A clock that a test moves forward. Give it to `date` with `DateGenerator { clock.now }`.
private final class TestClock: Sendable {
    private let value: Mutex<Date>

    init(_ date: Date) {
        value = Mutex(date)
    }

    var now: Date {
        value.withLock { $0 }
    }

    func set(_ date: Date) {
        value.withLock { $0 = date }
    }
}

private let utcCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// 2026-06-15 12:00 UTC.
private let referenceNow = Date(timeIntervalSince1970: 1_781_524_800)

private func day(_ offset: Int, hour: Int, from now: Date = referenceNow) -> Date {
    let start = utcCalendar.startOfDay(for: now)
    let day = utcCalendar.date(byAdding: .day, value: offset, to: start)!
    return utcCalendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
}

/// A milestone record whose streak starts on the given day offset.
private func record(_ milestone: Int, _ offset: Int) -> StreakMilestoneCalculations.Record {
    StreakMilestoneCalculations.Record(milestone: milestone, streakStart: day(offset, hour: 0))
}

/// Adds two brushes (a complete day) for each day offset.
@MainActor
private func addCompleteDays(_ offsets: ClosedRange<Int>, to profileID: UUID, in manager: ProfileManager) {
    for offset in offsets {
        for hour in [8, 20] {
            insertEvent(BrushingEvent(profileID: profileID, timestamp: day(offset, hour: hour)))
        }
    }
}

// MARK: - Schema

@MainActor
@Suite(.dependencies { try $0.bootstrapDatabase() })
struct LastCelebratedMilestoneColumnTests {
    @Test func columnDefaultsToZero() throws {
        @Dependency(\.defaultDatabase) var database
        let id = UUID(-1)
        try database.write { db in
            // Name only the old columns, so the database default fills the new one.
            try Profile.insert { ($0.id, $0.name) } values: { (id, "Emma") }.execute(db)
        }

        let stored = try database.read { db in
            try Profile
                .where { $0.id.eq(id) }
                .select { ($0.lastCelebratedMilestone, $0.celebratedStreakStart) }
                .fetchOne(db)
        }
        #expect(stored?.0 == 0)
        #expect(stored?.1 == nil)
        #expect(Profile(name: "Emma", birthday: testBirthday).lastCelebratedMilestone == 0)
        #expect(Profile(name: "Emma", birthday: testBirthday).celebratedStreakStart == nil)
    }

    @Test func writesReadAndWriteTheColumns() throws {
        @Dependency(\.defaultDatabase) var database
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        #expect(milestoneRecord(for: profile.id) == .none)

        setMilestoneRecord(record(14, -20), for: profile.id)

        #expect(milestoneRecord(for: profile.id) == record(14, -20))
        let stored = try database.read { db in try Profile.find(profile.id).fetchOne(db) }
        #expect(stored?.lastCelebratedMilestone == 14)
        #expect(stored?.celebratedStreakStart == record(14, -20).streakStart)
    }

    @Test func updateProfileKeepsTheStoredMilestone() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        setMilestoneRecord(record(7, -9), for: profile.id)

        // The edit screen saves a new Profile value that has the default.
        manager.updateProfile(Profile(id: profile.id, name: "Emma Rose", birthday: testBirthday))

        #expect(manager.getProfile(by: profile.id)?.name == "Emma Rose")
        #expect(milestoneRecord(for: profile.id) == record(7, -9))
    }

    @Test func unknownProfileReadsNil() throws {
        @Dependency(\.defaultDatabase) var database
        let stored = try database.read { db in try StreakMilestoneWrites.record(for: UUID(-1), in: db) }
        #expect(stored == nil)
    }

    @Test func setRecordDoesNotCreateAProfile() throws {
        @Dependency(\.defaultDatabase) var database
        try database.write { db in try StreakMilestoneWrites.setRecord(record(3, -3), for: UUID(-1), in: db) }
        #expect(try database.read { db in try Profile.fetchCount(db) } == 0)
    }
}

// MARK: - StreakMilestoneWrites.evaluate

@MainActor
@Suite(.dependencies { try $0.bootstrapDatabase() })
struct StreakMilestoneEvaluateTests {
    @Dependency(\.defaultDatabase) var database

    private func evaluate(
        _ profileID: UUID,
        repairedGap: StreakKeeperCalculations.Opportunity? = nil
    ) throws -> StreakMilestoneCalculations.Milestone? {
        try database.write { db in
            try StreakMilestoneWrites.evaluate(
                profileID: profileID,
                now: referenceNow,
                calendar: utcCalendar,
                repairedGap: repairedGap,
                in: db
            )
        }
    }

    @Test func storesTheRecordAndReturnsTheMilestone() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        addCompleteDays(-2 ... 0, to: profile.id, in: manager)

        let milestone = try evaluate(profile.id)

        #expect(milestone?.days == 3)
        #expect(milestoneRecord(for: profile.id) == record(3, -2))
        #expect(try evaluate(profile.id) == nil)
        #expect(milestoneRecord(for: profile.id) == record(3, -2))
    }

    /// A repaired gap on the given day offset after a broken streak of the given length.
    private func gap(_ offset: Int, brokenStreakLength: Int) -> StreakKeeperCalculations.Opportunity {
        StreakKeeperCalculations.Opportunity(
            gapDay: day(offset, hour: 0),
            existingBrushCount: 0,
            syntheticEventsNeeded: 2,
            brokenStreakLength: brokenStreakLength,
            currentRunLength: 0
        )
    }

    @Test func repairedGapHidesAnOldMilestoneAndStoresIt() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        // Days -8 to -2 are the broken 7-day streak. Day -1 is the repaired gap.
        addCompleteDays(-8 ... 0, to: profile.id, in: manager)

        #expect(try evaluate(profile.id, repairedGap: gap(-1, brokenStreakLength: 7)) == nil)
        #expect(milestoneRecord(for: profile.id) == record(7, -8))
    }

    /// A sync delete after the purchase leaves the gap day incomplete again. The two runs are
    /// apart, so the old streak does not count as celebrated for the new 3-day run.
    @Test func repairedGapThatIsNoLongerCompleteRestoresNothing() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        addCompleteDays(-10 ... -4, to: profile.id, in: manager)
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: day(-3, hour: 8)))
        addCompleteDays(-2 ... 0, to: profile.id, in: manager)

        let milestone = try evaluate(profile.id, repairedGap: gap(-3, brokenStreakLength: 7))

        #expect(milestone?.days == 3)
        #expect(milestoneRecord(for: profile.id) == record(3, -2))
    }

    /// A sync delete after the purchase empties a day after the repaired gap. The gap day stays
    /// complete, but the current 3-day run no longer holds it, so the run celebrates 3.
    @Test func repairedGapThatTheCurrentStreakNoLongerHoldsRestoresNothing() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        addCompleteDays(-12 ... -5, to: profile.id, in: manager)
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: day(-3, hour: 8)))
        addCompleteDays(-2 ... 0, to: profile.id, in: manager)

        let milestone = try evaluate(profile.id, repairedGap: gap(-5, brokenStreakLength: 7))

        #expect(milestone?.days == 3)
        #expect(milestoneRecord(for: profile.id) == record(3, -2))
    }

    /// On 2018-11-04, daylight saving time in São Paulo skipped midnight, so that day starts at
    /// 01:00. The days from November 4 to the gap on November 7 are still 3.
    @Test func restoredStreakLengthCountsADaylightSavingDayAsOneDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        func start(_ dayOfMonth: Int) throws -> Date {
            calendar.startOfDay(for: try #require(calendar.date(from: DateComponents(year: 2018, month: 11, day: dayOfMonth, hour: 12))))
        }
        let opportunity = StreakKeeperCalculations.Opportunity(
            gapDay: try start(7),
            existingBrushCount: 0,
            syntheticEventsNeeded: 2,
            brokenStreakLength: 3,
            currentRunLength: 0
        )

        let restored = StreakMilestoneWrites.restoredStreakLength(
            repairedGap: opportunity,
            currentStreakStart: try start(4),
            calendar: calendar
        )

        #expect(restored == 3)
    }

    /// On 2019-05-01, the Japanese calendar changed era from Heisei to Reiwa. The days from
    /// April 28 to the gap on May 1 are still 3.
    @Test func restoredStreakLengthCountsAcrossAnEraChange() throws {
        var calendar = Calendar(identifier: .japanese)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        func start(month: Int, day: Int) throws -> Date {
            calendar.startOfDay(for: try #require(gregorian.date(from: DateComponents(year: 2019, month: month, day: day, hour: 12))))
        }
        let opportunity = StreakKeeperCalculations.Opportunity(
            gapDay: try start(month: 5, day: 1),
            existingBrushCount: 0,
            syntheticEventsNeeded: 2,
            brokenStreakLength: 3,
            currentRunLength: 0
        )

        let restored = StreakMilestoneWrites.restoredStreakLength(
            repairedGap: opportunity,
            currentStreakStart: try start(month: 4, day: 28),
            calendar: calendar
        )

        #expect(restored == 3)
    }

    @Test func restoredStreakLengthIsCappedAtTheHeldDays() {
        let opportunity = gap(-3, brokenStreakLength: 7)
        func restored(startOffset: Int?) -> Int {
            StreakMilestoneWrites.restoredStreakLength(
                repairedGap: opportunity,
                currentStreakStart: startOffset.map { day($0, hour: 0) },
                calendar: utcCalendar
            )
        }
        #expect(restored(startOffset: -10) == 7)
        #expect(restored(startOffset: -6) == 3)
        #expect(restored(startOffset: -3) == 0)
        #expect(restored(startOffset: -2) == 0)
        #expect(restored(startOffset: nil) == 0)
        #expect(StreakMilestoneWrites.restoredStreakLength(
            repairedGap: nil,
            currentStreakStart: day(-10, hour: 0),
            calendar: utcCalendar
        ) == 0)
    }

    @Test func unknownProfileReturnsNilAndWritesNothing() throws {
        #expect(try evaluate(UUID(-1)) == nil)
        #expect(try database.read { db in try Profile.fetchCount(db) } == 0)
    }
}

// MARK: - Carry-over from the key-value store

private let carriedProfileID = UUID(-11)
private let otherProfileID = UUID(-12)

private func storeWithLegacyProfilesAndMilestone() throws -> FakeKeyValueStore {
    func legacyProfile(id: UUID, eventID: UUID, name: String, extraEvents: [LegacyBrushingEvent] = []) -> LegacyProfile {
        LegacyProfile(
            id: id,
            name: name,
            birthday: Date(timeIntervalSince1970: 1_500_000_000),
            avatarImageData: nil,
            selectedAlbumIdentifier: nil,
            imageRevealStyle: ImageRevealStyle.fade.rawValue,
            tintColor: ProfileColor.green.rawValue,
            brushingEvents: [
                LegacyBrushingEvent(
                    id: eventID,
                    timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                    photoLocalIdentifier: "photo-1"
                )
            ] + extraEvents,
            brushingReminder: LegacyBrushingReminder(
                morningEnabled: true, morningHour: 6, morningMinute: 45,
                eveningEnabled: false, eveningHour: 19, eveningMinute: 30
            )
        )
    }
    let data = try JSONEncoder().encode([
        legacyProfile(id: carriedProfileID, eventID: UUID(-21), name: "Carried", extraEvents: [
            LegacyBrushingEvent(id: UUID(-22), timestamp: day(-1, hour: 8), photoLocalIdentifier: nil),
            LegacyBrushingEvent(id: UUID(-23), timestamp: day(-1, hour: 20), photoLocalIdentifier: nil)
        ]),
        legacyProfile(id: otherProfileID, eventID: UUID(-24), name: "Other")
    ])
    return FakeKeyValueStore(
        data: ["brushing.profiles": data],
        integers: [
            "streakMilestone.\(carriedProfileID.uuidString)": 14,
            "streakMilestone.\(UUID(-13).uuidString)": 30
        ]
    )
}

@MainActor
@Suite(.dependencies {
    $0.keyValueStore = try storeWithLegacyProfilesAndMilestone()
    $0.calendar = utcCalendar
    try $0.bootstrapDatabase()
})
struct LastCelebratedMilestoneCarryOverTests {
    @Test func migrationCopiesTheStoredMilestone() {
        let manager = ProfileManager()

        // The old record goes to the most recent run of complete days.
        #expect(milestoneRecord(for: carriedProfileID) == record(14, -1))
        #expect(milestoneRecord(for: otherProfileID) == .none)
    }

    @Test func legacyImportKeepsAllFieldsWithAllMigrationsApplied() throws {
        let manager = ProfileManager()

        #expect(manager.profiles.count == 2)
        let profile = try #require(manager.getProfile(by: carriedProfileID))
        #expect(profile.name == "Carried")
        #expect(profile.imageRevealStyle == .fade)
        #expect(profile.tintColor == .green)
        #expect(profile.birthday == Date(timeIntervalSince1970: 1_500_000_000))
        #expect(profile.brushingReminder == BrushingReminder(
            morningEnabled: true, morningHour: 6, morningMinute: 45,
            eveningEnabled: false, eveningHour: 19, eveningMinute: 30
        ))
        let events = manager.events(for: otherProfileID)
        #expect(events.map(\.photoLocalIdentifier) == ["photo-1"])
        #expect(events.map(\.isStreakKeeper) == [false])
        #expect(manager.events(for: carriedProfileID).count == 3)
    }
}

// MARK: - Celebration rule in the view model

@MainActor
@Suite(.dependencies {
    try $0.bootstrapDatabase()
    $0.date.now = referenceNow
    $0.calendar = utcCalendar
})
struct ProfileDetailMilestoneTests {
    private func makeViewModel(_ manager: ProfileManager, _ profile: Profile) -> ProfileDetailViewModel {
        ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
    }

    private func addTokens(_ manager: ProfileManager, _ profile: Profile) {
        insertLedgerEntries([
            TokenLedgerEntry(
                profileID: profile.id,
                amount: RewardItem.streakKeeper.cost,
                reason: .brushSession,
                timestamp: testNow
            )
        ])
    }

    @Test func dateDependencyControlsStreakAndBirthday() {
        let manager = ProfileManager()
        let birthday = utcCalendar.date(byAdding: .year, value: -6, to: referenceNow)!
        let profile = Profile(name: "Emma", birthday: birthday)
        manager.addProfile(profile)
        addCompleteDays(-2 ... -1, to: profile.id, in: manager)
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: day(0, hour: 8)))

        let viewModel = makeViewModel(manager, profile)

        #expect(viewModel.state.isBirthday)
        #expect(viewModel.state.currentStreak == 2)
        #expect(viewModel.state.todayBrushCount == 1)
        #expect(viewModel.todayBrushingEvents.count == 1)
        #expect(viewModel.previousBrushingEvents.count == ProfileDetailViewModel.Constants.recentBrushingEventsLimit)
    }

    @Test func viewingABrokenStreakKeepsTheRecord() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        addCompleteDays(-40 ... -2, to: profile.id, in: manager)
        setMilestoneRecord(record(30, -40), for: profile.id)

        let viewModel = makeViewModel(manager, profile)

        #expect(viewModel.state.currentStreak == 0)
        #expect(milestoneRecord(for: profile.id).milestone == 30)
    }

    @Test func streakKeeperRestoreDoesNotRepeatAnOldMilestone() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        // A 79-day streak ends two days ago. Yesterday is missed.
        addCompleteDays(-80 ... -2, to: profile.id, in: manager)
        setMilestoneRecord(record(30, -80), for: profile.id)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)
        #expect(viewModel.state.currentStreak == 0)

        let redemption = try redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        viewModel.rewardPurchased(.streakKeeper(redemption))

        try await viewModel.$activity.load()
        #expect(viewModel.state.currentStreak == 80)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(viewModel.state.showStreakMilestone == false)
        #expect(milestoneRecord(for: profile.id).milestone == 30)
    }

    /// The screen starts with no events. Then sync adds a 7-day streak that ends two days ago,
    /// with no milestone record. A purchase through the shop must use the gap that the redeem
    /// filled, not a snapshot from before the sync. The broken streak already reached 7, so
    /// the restore must not show 7.
    @Test func streakKeeperRestoreAfterSyncedEventsDoesNotRepeatAnOldMilestone() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let viewModel = makeViewModel(manager, profile)
        #expect(viewModel.state.currentStreak == 0)

        addCompleteDays(-8 ... -2, to: profile.id, in: manager)
        addTokens(manager, profile)
        viewModel.tokensTapped()
        let shop = try #require(viewModel.rewardsShopViewModel)
        try await shop.$activity.load()
        shop.itemTapped(.streakKeeper)
        shop.confirmPurchase()
        #expect(shop.state.errorMessage == nil)

        try await viewModel.$activity.load()
        #expect(viewModel.state.currentStreak == 8)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(viewModel.state.showStreakMilestone == false)
        #expect(milestoneRecord(for: profile.id) == record(7, -8))
    }

    /// The check after a purchase takes the state of the gap day from the redemption, not from
    /// a read. A redemption that says the gap day is not complete restores no old milestone.
    @Test func purchaseCheckUsesTheGapDayStateOfTheRedemption() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        addCompleteDays(-8 ... -2, to: profile.id, in: manager)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)

        let redemption = try redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        #expect(redemption.isGapDayComplete)
        viewModel.rewardPurchased(.streakKeeper(StreakKeeperWrites.Redemption(
            opportunity: redemption.opportunity,
            isGapDayComplete: false
        )))

        #expect(viewModel.state.streakMilestoneMessage == StreakMilestoneCalculations.message(for: 7))
        #expect(milestoneRecord(for: profile.id) == record(7, -8))
    }

    @Test func streakKeeperRestoreAfterBrushingTodayDoesNotRepeatAnOldMilestone() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        addCompleteDays(-80 ... -2, to: profile.id, in: manager)
        setMilestoneRecord(record(30, -80), for: profile.id)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)

        // Brushing today starts a new 1-day run. The old record does not count for it, but it
        // stays, because a Streak Keeper can join the two streaks again.
        addCompleteDays(0 ... 0, to: profile.id, in: manager)
        viewModel.brushingCompleted()
        try await viewModel.$activity.load()
        #expect(viewModel.state.currentStreak == 1)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(milestoneRecord(for: profile.id) == record(30, -80))

        let redemption = try redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        viewModel.rewardPurchased(.streakKeeper(redemption))

        try await viewModel.$activity.load()
        #expect(viewModel.state.currentStreak == 81)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(milestoneRecord(for: profile.id) == record(30, -80))
    }

    @Test func streakKeeperRestoreAfterARebuiltMilestoneDoesNotRepeatAnOldMilestone() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        // A 40-day streak, one missed day, then a new 3-day run that celebrated 3.
        addCompleteDays(-44 ... -5, to: profile.id, in: manager)
        addCompleteDays(-3 ... -1, to: profile.id, in: manager)
        setMilestoneRecord(record(3, -3), for: profile.id)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)
        #expect(viewModel.state.currentStreak == 3)

        let redemption = try redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        viewModel.rewardPurchased(.streakKeeper(redemption))

        try await viewModel.$activity.load()
        #expect(viewModel.state.currentStreak == 44)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(milestoneRecord(for: profile.id) == record(30, -44))
    }

    @Test func streakKeeperRestoreThatReachesANewMilestoneShowsIt() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        // A 5-day streak that celebrated 3, one missed day, then one complete day.
        addCompleteDays(-7 ... -3, to: profile.id, in: manager)
        addCompleteDays(-1 ... -1, to: profile.id, in: manager)
        setMilestoneRecord(record(3, -7), for: profile.id)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)

        let redemption = try redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        viewModel.rewardPurchased(.streakKeeper(redemption))

        try await viewModel.$activity.load()
        #expect(viewModel.state.currentStreak == 7)
        #expect(viewModel.state.streakMilestoneMessage == StreakMilestoneCalculations.message(for: 7))
        #expect(milestoneRecord(for: profile.id) == record(7, -7))
    }

    @Test func realLossAndRebuildCelebratesEachMilestoneAgain() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        // A 10-day streak that celebrated 7 ends three days ago. Two days are missed, so a
        // Streak Keeper cannot repair it.
        addCompleteDays(-12 ... -3, to: profile.id, in: manager)
        setMilestoneRecord(record(7, -12), for: profile.id)

        let clock = TestClock(day(0, hour: 8))
        try await withDependencies {
            $0.date = DateGenerator { clock.now }
        } operation: {
            let viewModel = makeViewModel(manager, profile)
            #expect(viewModel.state.currentStreak == 0)

            var celebrated: [Int: Int] = [:]
            for dayIndex in 0..<30 {
                for hour in [8, 20] {
                    let time = day(dayIndex, hour: hour)
                    clock.set(time)
                    insertEvent(BrushingEvent(profileID: profile.id, timestamp: time))
                    viewModel.brushingCompleted()
                    if let message = viewModel.state.streakMilestoneMessage {
                        let milestone = StreakMilestoneCalculations.milestones.first {
                            StreakMilestoneCalculations.message(for: $0) == message
                        }
                        celebrated[dayIndex + 1] = milestone
                        viewModel.state.streakMilestoneMessage = nil
                    }
                }
            }

            #expect(celebrated == [3: 3, 7: 7, 14: 14, 30: 30])
            try await viewModel.$activity.load()
            #expect(viewModel.state.currentStreak == 30)
            #expect(milestoneRecord(for: profile.id) == record(30, 0))
        }
    }
}

// MARK: - Review regressions (PR 35)

/// Brushes a complete day through the view model, the way the app does, and returns the
/// milestones that the day celebrated.
@MainActor
private func brushDay(
    _ offset: Int,
    profileID: UUID,
    manager: ProfileManager,
    viewModel: ProfileDetailViewModel,
    clock: TestClock
) -> [Int] {
    var celebrated: [Int] = []
    for hour in [8, 20] {
        let time = day(offset, hour: hour)
        clock.set(time)
        insertEvent(BrushingEvent(profileID: profileID, timestamp: time))
        viewModel.brushingCompleted()
        if let message = viewModel.state.streakMilestoneMessage {
            celebrated += StreakMilestoneCalculations.milestones.filter {
                StreakMilestoneCalculations.message(for: $0) == message
            }
            viewModel.state.streakMilestoneMessage = nil
        }
    }
    return celebrated
}

@MainActor
@Suite(.dependencies {
    try $0.bootstrapDatabase()
    $0.calendar = utcCalendar
})
struct ProfileDetailMilestoneReviewTests {
    @Test func historyBackfillAfterABrokenStreakCelebratesTheRebuiltRun() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let clock = TestClock(day(-10, hour: 8))
        try await withDependencies {
            $0.date = DateGenerator { clock.now }
        } operation: {
            let viewModel = ProfileDetailViewModel(
                profileManager: manager, profileId: profile.id, photoService: FakePhotoService()
            )
            var celebrated: [Int] = []
            for offset in -10 ... -8 {
                celebrated += brushDay(
                    offset, profileID: profile.id, manager: manager, viewModel: viewModel, clock: clock
                )
            }
            #expect(celebrated == [3])

            // Days -7 to -4 are missed. A parent then adds days -3 to -1 in the history
            // screen, which only refreshes the profile. The first brush today sees a 3-day
            // streak and the old record of 3.
            clock.set(day(0, hour: 7))
            addCompleteDays(-3 ... -1, to: profile.id, in: manager)

            let today = brushDay(0, profileID: profile.id, manager: manager, viewModel: viewModel, clock: clock)
            try await viewModel.$activity.load()
            #expect(viewModel.state.currentStreak == 4)
            #expect(today == [3])
        }
    }

    @Test func consecutiveStreakKeeperPurchasesCelebrateANewMilestone() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let clock = TestClock(day(-9, hour: 8))
        try await withDependencies {
            $0.date = DateGenerator { clock.now }
        } operation: {
            let viewModel = ProfileDetailViewModel(
                profileManager: manager, profileId: profile.id, photoService: FakePhotoService()
            )
            // Five days, a miss, one day, a miss, one day.
            var celebrated: [Int] = []
            for offset in [-9, -8, -7, -6, -5, -3, -1] {
                celebrated += brushDay(
                    offset, profileID: profile.id, manager: manager, viewModel: viewModel, clock: clock
                )
            }
            #expect(celebrated == [3])
            insertLedgerEntries([
                TokenLedgerEntry(
                    profileID: profile.id,
                    amount: 2 * RewardItem.streakKeeper.cost,
                    reason: .brushSession,
                    timestamp: testNow
                )
            ])
            clock.set(day(0, hour: 7))

            let redemption = try redeemStreakKeeper(for: profile.id, now: clock.now, calendar: utcCalendar)
            viewModel.rewardPurchased(.streakKeeper(redemption))
            try await viewModel.$activity.load()
            #expect(viewModel.state.currentStreak == 3)
            #expect(viewModel.state.streakMilestoneMessage == StreakMilestoneCalculations.message(for: 3))
            viewModel.state.streakMilestoneMessage = nil

            let secondRedemption = try redeemStreakKeeper(for: profile.id, now: clock.now, calendar: utcCalendar)
            viewModel.rewardPurchased(.streakKeeper(secondRedemption))
            try await viewModel.$activity.load()
            #expect(viewModel.state.currentStreak == 9)
            #expect(viewModel.state.streakMilestoneMessage == StreakMilestoneCalculations.message(for: 7))
        }
    }
}
