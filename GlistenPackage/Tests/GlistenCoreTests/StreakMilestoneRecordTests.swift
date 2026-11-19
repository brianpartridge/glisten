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

/// Adds two brushes (a complete day) for each day offset.
@MainActor
private func addCompleteDays(_ offsets: ClosedRange<Int>, to profileID: UUID, in manager: ProfileManager) {
    for offset in offsets {
        for hour in [8, 20] {
            manager.addEvent(BrushingEvent(profileID: profileID, timestamp: day(offset, hour: hour)))
        }
    }
}

// MARK: - Schema

@MainActor
@Suite(.dependencies { try $0.bootstrapDatabase() })
struct LastCelebratedMilestoneColumnTests {
    @Test func columnDefaultsToZero() throws {
        @Dependency(\.defaultDatabase) var database
        let id = UUID()
        try database.write { db in
            // Name only the old columns, so the database default fills the new one.
            try Profile.insert { ($0.id, $0.name) } values: { (id, "Emma") }.execute(db)
        }

        let stored = try database.read { db in
            try Profile.where { $0.id.eq(id) }.select(\.lastCelebratedMilestone).fetchOne(db)
        }
        #expect(stored == 0)
        #expect(Profile(name: "Emma").lastCelebratedMilestone == 0)
    }

    @Test func managerReadsAndWritesTheColumn() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 0)

        manager.setLastCelebratedMilestone(14, for: profile.id)

        #expect(manager.lastCelebratedMilestone(for: profile.id) == 14)
        #expect(ProfileManager().lastCelebratedMilestone(for: profile.id) == 14)
    }

    @Test func updateProfileKeepsTheStoredMilestone() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)
        manager.setLastCelebratedMilestone(7, for: profile.id)

        // The edit screen saves a new Profile value that has the default.
        manager.updateProfile(Profile(id: profile.id, name: "Emma Rose"))

        #expect(manager.getProfile(by: profile.id)?.name == "Emma Rose")
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 7)
    }

    @Test func unknownProfileReadsZero() {
        #expect(ProfileManager().lastCelebratedMilestone(for: UUID()) == 0)
    }
}

// MARK: - Carry-over from the key-value store

private let carriedProfileID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!
private let otherProfileID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C2")!

private func storeWithLegacyProfilesAndMilestone() throws -> FakeKeyValueStore {
    func legacyProfile(id: UUID, name: String) -> LegacyProfile {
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
                    id: UUID(),
                    timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                    photoLocalIdentifier: "photo-1"
                )
            ],
            brushingReminder: LegacyBrushingReminder(
                morningEnabled: true, morningHour: 6, morningMinute: 45,
                eveningEnabled: false, eveningHour: 19, eveningMinute: 30
            )
        )
    }
    let data = try JSONEncoder().encode([
        legacyProfile(id: carriedProfileID, name: "Carried"),
        legacyProfile(id: otherProfileID, name: "Other")
    ])
    return FakeKeyValueStore(
        data: ["brushing.profiles": data],
        integers: [
            "streakMilestone.\(carriedProfileID.uuidString)": 14,
            "streakMilestone.\(UUID().uuidString)": 30
        ]
    )
}

@MainActor
@Suite(.dependencies {
    $0.keyValueStore = try storeWithLegacyProfilesAndMilestone()
    try $0.bootstrapDatabase()
})
struct LastCelebratedMilestoneCarryOverTests {
    @Test func migrationCopiesTheStoredMilestone() {
        let manager = ProfileManager()

        #expect(manager.lastCelebratedMilestone(for: carriedProfileID) == 14)
        #expect(manager.lastCelebratedMilestone(for: otherProfileID) == 0)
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
        let events = manager.events(for: carriedProfileID)
        #expect(events.map(\.photoLocalIdentifier) == ["photo-1"])
        #expect(events.map(\.isStreakKeeper) == [false])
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
        manager.addLedgerEntries([
            TokenLedgerEntry(profileID: profile.id, amount: RewardItem.streakKeeper.cost, reason: .brushSession)
        ])
    }

    @Test func dateDependencyControlsStreakAndBirthday() {
        let manager = ProfileManager()
        let birthday = utcCalendar.date(byAdding: .year, value: -6, to: referenceNow)!
        let profile = Profile(name: "Emma", birthday: birthday)
        manager.addProfile(profile)
        addCompleteDays(-2 ... -1, to: profile.id, in: manager)
        manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: day(0, hour: 8)))

        let viewModel = makeViewModel(manager, profile)

        #expect(viewModel.state.isBirthday)
        #expect(viewModel.state.currentStreak == 2)
        #expect(viewModel.state.todayBrushCount == 1)
        #expect(viewModel.todayBrushingEvents.count == 1)
        #expect(viewModel.previousBrushingEvents.count == ProfileDetailViewModel.Constants.recentBrushingEventsLimit)
    }

    @Test func viewingABrokenStreakKeepsTheRecord() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)
        addCompleteDays(-40 ... -2, to: profile.id, in: manager)
        manager.setLastCelebratedMilestone(30, for: profile.id)

        let viewModel = makeViewModel(manager, profile)

        #expect(viewModel.state.currentStreak == 0)
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 30)
    }

    @Test func streakKeeperRestoreDoesNotRepeatAnOldMilestone() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)
        // A 79-day streak ends two days ago. Yesterday is missed.
        addCompleteDays(-80 ... -2, to: profile.id, in: manager)
        manager.setLastCelebratedMilestone(30, for: profile.id)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)
        #expect(viewModel.state.currentStreak == 0)

        try manager.redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        viewModel.rewardPurchased()

        #expect(viewModel.state.currentStreak == 80)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(viewModel.state.showStreakMilestone == false)
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 30)
    }

    @Test func streakKeeperRestoreAfterBrushingTodayDoesNotRepeatAnOldMilestone() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)
        addCompleteDays(-80 ... -2, to: profile.id, in: manager)
        manager.setLastCelebratedMilestone(30, for: profile.id)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)

        // Brushing today starts a new 1-day run. The old record is from a broken streak.
        addCompleteDays(0 ... 0, to: profile.id, in: manager)
        viewModel.brushingCompleted()
        #expect(viewModel.state.currentStreak == 1)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 0)

        try manager.redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        viewModel.rewardPurchased()

        #expect(viewModel.state.currentStreak == 81)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 30)
    }

    @Test func streakKeeperRestoreAfterARebuiltMilestoneDoesNotRepeatAnOldMilestone() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)
        // A 40-day streak, one missed day, then a new 3-day run that celebrated 3.
        addCompleteDays(-44 ... -5, to: profile.id, in: manager)
        addCompleteDays(-3 ... -1, to: profile.id, in: manager)
        manager.setLastCelebratedMilestone(3, for: profile.id)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)
        #expect(viewModel.state.currentStreak == 3)

        try manager.redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        viewModel.rewardPurchased()

        #expect(viewModel.state.currentStreak == 44)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 30)
    }

    @Test func streakKeeperRestoreThatReachesANewMilestoneShowsIt() throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)
        // A 5-day streak that celebrated 3, one missed day, then one complete day.
        addCompleteDays(-7 ... -3, to: profile.id, in: manager)
        addCompleteDays(-1 ... -1, to: profile.id, in: manager)
        manager.setLastCelebratedMilestone(3, for: profile.id)
        addTokens(manager, profile)
        let viewModel = makeViewModel(manager, profile)

        try manager.redeemStreakKeeper(for: profile.id, now: referenceNow, calendar: utcCalendar)
        viewModel.rewardPurchased()

        #expect(viewModel.state.currentStreak == 7)
        #expect(viewModel.state.streakMilestoneMessage == StreakMilestoneCalculations.message(for: 7))
        #expect(manager.lastCelebratedMilestone(for: profile.id) == 7)
    }

    @Test func realLossAndRebuildCelebratesEachMilestoneAgain() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma")
        manager.addProfile(profile)
        // A 10-day streak that celebrated 7 ends three days ago. Two days are missed, so a
        // Streak Keeper cannot repair it.
        addCompleteDays(-12 ... -3, to: profile.id, in: manager)
        manager.setLastCelebratedMilestone(7, for: profile.id)

        let clock = TestClock(day(0, hour: 8))
        withDependencies {
            $0.date = DateGenerator { clock.now }
        } operation: {
            let viewModel = makeViewModel(manager, profile)
            #expect(viewModel.state.currentStreak == 0)

            var celebrated: [Int: Int] = [:]
            for dayIndex in 0..<30 {
                for hour in [8, 20] {
                    let time = day(dayIndex, hour: hour)
                    clock.set(time)
                    manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: time))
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
            #expect(viewModel.state.currentStreak == 30)
            #expect(manager.lastCelebratedMilestone(for: profile.id) == 30)
        }
    }
}
