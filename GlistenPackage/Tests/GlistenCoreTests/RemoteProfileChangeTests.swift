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
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct ProfileListRemoteChangeTests {
    private func makeList() -> ProfileListViewModel {
        ProfileListViewModel(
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
}

// MARK: - Profile detail

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct ProfileDetailRemoteChangeTests {
    @Test
    func outsideEventsUpdateCountsAndStreakWithNoCelebration() async throws {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = ProfileDetailViewModel(profileId: emmaID, photoService: FakePhotoService())
        #expect(model.state.brushingEventCount == 0)

        // Two brushes on each of the last 7 days: a 7-day streak, which is a milestone.
        try writeOutside { db in
            for day in -6...0 {
                for hour in [7, 9] {
                    try BrushingEvent.insert {
                        BrushingEvent(id: testID(site: 1, day: day, hour: hour), profileID: emmaID, timestamp: .testDay(day, hour: hour))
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
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = ProfileDetailViewModel(profileId: emmaID, photoService: FakePhotoService())

        try writeOutside { db in
            try Profile.find(emmaID).update { $0.name = "Emma B" }.execute(db)
        }

        try await waitUntil { model.state.profileName == "Emma B" }
        #expect(model.state.profileName == "Emma B")
    }

    @Test
    func historyAndShopRefreshOnAnOutsideChange() async throws {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let history = BrushingHistoryViewModel(profileId: emmaID, photoService: FakePhotoService())
        let shop = RewardsShopViewModel(profileId: emmaID)

        try writeOutside { db in
            try BrushingEvent.insert { BrushingEvent(id: UUID(-1002), profileID: emmaID, timestamp: testNow) }.execute(db)
            try TokenLedgerEntry.insert {
                TokenLedgerEntry(id: UUID(-1003), profileID: emmaID, amount: 4, reason: .brushSession, timestamp: testNow)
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
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct ReminderSyncTests {
    /// Starts `run()` in a task. The caller cancels the task at the end of the test.
    private func makeSync() async -> (FakeNotificationScheduler, ReminderSync, Task<Void, Never>) {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        insertProfile(Profile(id: noahID, name: "Noah", birthday: testBirthday))
        let scheduler = FakeNotificationScheduler()
        let sync = ReminderSync(notificationScheduler: scheduler)
        // The fetch read both profiles at init, so the init takes them as the base. A later
        // delivery of the same rows has the same fingerprint and reschedules nothing.
        let task = Task { await sync.run() }
        return (scheduler, sync, task)
    }

    @Test
    func reminderEditReschedules() async throws {
        let (scheduler, sync, task) = await makeSync()
        defer { task.cancel() }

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
        let (scheduler, sync, task) = await makeSync()
        defer { task.cancel() }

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
        let (scheduler, sync, task) = await makeSync()
        defer { task.cancel() }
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
        let (scheduler, sync, task) = await makeSync()
        defer { task.cancel() }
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

    /// A change that commits before `run()` starts reschedules when the run starts, because the
    /// base fingerprint comes from the read at init.
    @Test
    func aChangeBeforeTheRunStartsReschedules() async throws {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let scheduler = FakeNotificationScheduler()
        let sync = ReminderSync(notificationScheduler: scheduler)
        try writeOutside { db in
            try Profile.find(emmaID).update {
                $0.brushingReminder.morningEnabled = true
            }
            .execute(db)
        }

        let task = Task { await sync.run() }
        defer { task.cancel() }

        try await waitUntil { scheduler.rescheduleAllCallCount == 1 }
        #expect(scheduler.rescheduleAllCallCount == 1)
    }

    /// The view cancels the task when it goes away. The run then ends. The test cancels only
    /// after a change rescheduled, so the run listens when the cancel comes.
    @Test
    func aCancelEndsTheRun() async throws {
        let (scheduler, _, task) = await makeSync()
        try writeOutside { db in
            try Profile.find(emmaID).update {
                $0.brushingReminder.morningEnabled = true
            }
            .execute(db)
        }
        try await waitUntil { scheduler.rescheduleAllCallCount == 1 }

        task.cancel()
        try await waitForEnd(of: task)
    }

    /// The event commits first. The profile insert after it is the only change to a
    /// reminder fingerprint, so exactly one reschedule follows.
    @Test
    func eventChangeDoesNotReschedule() async throws {
        let (scheduler, sync, task) = await makeSync()
        defer { task.cancel() }

        try writeOutside { db in
            try BrushingEvent.insert { BrushingEvent(id: UUID(-1004), profileID: emmaID, timestamp: testNow) }.execute(db)
        }
        try writeOutside { db in
            try Profile.insert { Profile(id: UUID(-1005), name: "Ava", birthday: testBirthday) }.execute(db)
        }

        // The fetch observes only the profiles table, so the event commit wakes nothing. The
        // reschedule that the insert causes is the first and only one.
        try await waitUntil { scheduler.rescheduleAllCallCount >= 1 }
        #expect(scheduler.rescheduleAllCallCount == 1)
        withExtendedLifetime(sync) {}
    }
}
