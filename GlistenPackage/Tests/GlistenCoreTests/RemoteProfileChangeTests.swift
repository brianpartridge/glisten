//
//  RemoteProfileChangeTests.swift
//  GlistenCoreTests
//
//  A write from outside the screens, for example a change from iCloud sync, reaches each
//  screen through its fetch. Side effects follow only real changes.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

/// Writes a change outside the screens, as the sync engine does.
@MainActor
private func writeOutside(_ change: (Database) throws -> Void) throws {
    @Dependency(\.defaultDatabase) var database
    try database.write(change)
}

private let emmaID = UUID(-1)
private let noahID = UUID(-2)

// MARK: - Profile list

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct ProfileListRemoteChangeTests {
    private func makeList() -> ProfileListViewModel {
        ProfileListViewModel(
            profileManager: ProfileManager(),
            navigationStore: NavigationStore(),
            makePhotoService: { FakePhotoService() }
        )
    }

    @Test
    func outsideInsertShowsInTheProfiles() async throws {
        let list = makeList()

        try writeOutside { db in
            try Profile.insert { Profile(id: emmaID, name: "Emma", birthday: testBirthday) }.execute(db)
        }

        try await waitUntil { list.profiles.map(\.id) == [emmaID] }
        #expect(list.profiles.map(\.id) == [emmaID])
    }

    @Test
    func outsideDeleteRemovesTheProfile() async throws {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let list = makeList()
        #expect(list.profiles.count == 1)

        try writeOutside { db in
            try Profile.find(emmaID).delete().execute(db)
        }

        try await waitUntil { list.profiles.isEmpty }
        #expect(list.profiles.isEmpty)
    }

    /// The fetch reads its first value and starts to observe in one step. A sync commit right
    /// after the first read, before any change arrives, must still reach the profiles.
    @Test
    func aCommitRightAfterTheFirstReadIsObserved() async throws {
        let list = makeList()
        #expect(list.profiles.isEmpty)
        try writeOutside { db in
            try Profile.insert { Profile(id: emmaID, name: "Emma", birthday: testBirthday) }.execute(db)
        }

        try await waitUntil { list.profiles.map(\.id) == [emmaID] }
        #expect(list.profiles.map(\.id) == [emmaID])
    }

    /// The onboarding checks of the app read `ProfileManager.profiles`.
    @Test
    func managerProfilesFollowAnOutsideInsert() async throws {
        let manager = ProfileManager()
        #expect(manager.profiles.isEmpty)

        try writeOutside { db in
            try Profile.insert { Profile(id: emmaID, name: "Emma", birthday: testBirthday) }.execute(db)
        }

        try await waitUntil { !manager.profiles.isEmpty }
        #expect(manager.profiles.map(\.id) == [emmaID])
    }
}

// MARK: - Profile detail

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct ProfileDetailRemoteChangeTests {
    @Test
    func outsideEventsUpdateCountsAndStreakWithNoCelebration() async throws {
        let manager = ProfileManager()
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = ProfileDetailViewModel(profileManager: manager, profileId: emmaID, photoService: FakePhotoService())
        model.viewAppeared()
        #expect(model.state.brushingEventCount == 0)

        // Two brushes on each of the last 7 days: a 7-day streak, which is a milestone.
        try writeOutside { db in
            for day in -6...0 {
                for hour in [7, 9] {
                    try BrushingEvent.insert {
                        BrushingEvent(profileID: emmaID, timestamp: .testDay(day, hour: hour))
                    }
                    .execute(db)
                }
            }
        }

        try await waitUntil { model.state.brushingEventCount == 14 }
        #expect(model.state.brushingEventCount == 14)
        #expect(model.state.currentStreak == 7)
        #expect(model.state.todayBrushCount == 2)
        #expect(!model.state.showStreakMilestone)
        #expect(!model.state.showConfetti)
        #expect(model.state.streakMilestoneMessage == nil)
        #expect(milestoneRecord(for: emmaID) == .none)
    }

    @Test
    func outsideProfileEditUpdatesTheName() async throws {
        let manager = ProfileManager()
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = ProfileDetailViewModel(profileManager: manager, profileId: emmaID, photoService: FakePhotoService())
        model.viewAppeared()

        try writeOutside { db in
            try Profile.find(emmaID).update { $0.name = "Emma B" }.execute(db)
        }

        try await waitUntil { model.state.profileName == "Emma B" }
        #expect(model.state.profileName == "Emma B")
    }

    @Test
    func historyAndShopRefreshOnAnOutsideChange() async throws {
        let manager = ProfileManager()
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let history = BrushingHistoryViewModel(profileManager: manager, profileId: emmaID, photoService: FakePhotoService())
        let shop = RewardsShopViewModel(profileManager: manager, profileId: emmaID)

        try writeOutside { db in
            try BrushingEvent.insert { BrushingEvent(profileID: emmaID, timestamp: testNow) }.execute(db)
            try TokenLedgerEntry.insert {
                TokenLedgerEntry(profileID: emmaID, amount: 4, reason: .brushSession, timestamp: testNow)
            }
            .execute(db)
        }

        try await waitUntil { history.state.totalCount == 1 }
        #expect(history.state.totalCount == 1)
        try await waitUntil { shop.state.tokenBalance == 4 }
        #expect(shop.state.tokenBalance == 4)
    }
}

// MARK: - Reminders

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct ReminderSyncTests {
    private func makeSync() async -> (ProfileManager, FakeNotificationScheduler, ReminderSync) {
        let manager = ProfileManager()
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        insertProfile(Profile(id: noahID, name: "Noah", birthday: testBirthday))
        let scheduler = FakeNotificationScheduler()
        let sync = ReminderSync(profileManager: manager, notificationScheduler: scheduler)
        sync.start()
        // The fetch read both profiles at init, so `start()` takes them as the base. A later
        // delivery of the same rows has the same fingerprint and reschedules nothing.
        return (manager, scheduler, sync)
    }

    @Test
    func reminderEditReschedules() async throws {
        let (_, scheduler, sync) = await makeSync()

        try writeOutside { db in
            try Profile.find(emmaID).update {
                $0.brushingReminder.morningEnabled = true
            }
            .execute(db)
        }

        try await waitUntil { scheduler.rescheduleAllCallCount == 1 }
        #expect(scheduler.rescheduleAllCallCount == 1)
        withExtendedLifetime(sync) {}
    }

    @Test
    func profileDeleteReschedules() async throws {
        let (_, scheduler, sync) = await makeSync()

        try writeOutside { db in
            try Profile.find(noahID).delete().execute(db)
        }

        try await waitUntil { scheduler.rescheduleAllCallCount == 1 }
        #expect(scheduler.rescheduleAllCallCount == 1)
        withExtendedLifetime(sync) {}
    }

    /// A synced profile skips the create screen, so nothing asked for permission. In the
    /// foreground, a synced reminder asks, and then all reminders are rescheduled.
    @Test
    func syncedReminderInTheForegroundAsksForPermission() async throws {
        let (_, scheduler, sync) = await makeSync()
        scheduler.permissionGranted = true
        await sync.appBecameActive()
        // No profile has a reminder yet, so nothing asks.
        #expect(scheduler.permissionRequestCount == 0)
        #expect(scheduler.rescheduleAllCallCount == 1)

        try writeOutside { db in
            try Profile.find(emmaID).update {
                $0.brushingReminder.eveningEnabled = true
            }
            .execute(db)
        }

        try await waitUntil { scheduler.rescheduleAllCallCount == 2 }
        #expect(scheduler.rescheduleAllCallCount == 2)
        #expect(scheduler.permissionRequestCount == 1)
        withExtendedLifetime(sync) {}
    }

    /// A change in the background asks for nothing. The next activation asks.
    @Test
    func syncedReminderInTheBackgroundAsksAtTheNextActivation() async throws {
        let (_, scheduler, sync) = await makeSync()
        await sync.appBecameActive()
        sync.appEnteredBackground()

        try writeOutside { db in
            try Profile.find(emmaID).update {
                $0.brushingReminder.morningEnabled = true
            }
            .execute(db)
        }
        try await waitUntil { scheduler.rescheduleAllCallCount == 2 }
        #expect(scheduler.rescheduleAllCallCount == 2)
        #expect(scheduler.permissionRequestCount == 0)

        await sync.appBecameActive()

        #expect(scheduler.permissionRequestCount == 1)
        #expect(scheduler.rescheduleAllCallCount == 3)
        withExtendedLifetime(sync) {}
    }

    /// The event commits first. The profile insert after it is the only change to a
    /// reminder fingerprint, so exactly one reschedule follows.
    @Test
    func eventChangeDoesNotReschedule() async throws {
        let (_, scheduler, sync) = await makeSync()

        try writeOutside { db in
            try BrushingEvent.insert { BrushingEvent(profileID: emmaID, timestamp: testNow) }.execute(db)
        }
        try writeOutside { db in
            try Profile.insert { Profile(name: "Ava", birthday: testBirthday) }.execute(db)
        }

        // The fetch observes only the profiles table, so the event commit wakes nothing. The
        // reschedule that the insert causes is the first and only one.
        try await waitUntil { scheduler.rescheduleAllCallCount >= 1 }
        #expect(scheduler.rescheduleAllCallCount == 1)
        withExtendedLifetime(sync) {}
    }
}
