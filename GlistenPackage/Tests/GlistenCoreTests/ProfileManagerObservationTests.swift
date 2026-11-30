//
//  ProfileManagerObservationTests.swift
//  GlistenCoreTests
//
//  A write that does not go through ProfileManager, for example a change from iCloud sync,
//  reloads the profiles and reaches each screen. Side effects follow only real changes.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

/// Waits until `condition` is true, for at most about 2 seconds. A database change reaches the
/// main actor in a new task, so a test must wait for it.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<2_000 {
        if condition() { return true }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(1))
    }
    return condition()
}

/// Writes a change outside `ProfileManager`, as the sync engine does.
@MainActor
private func writeOutside(_ change: (Database) throws -> Void) throws {
    @Dependency(\.defaultDatabase) var database
    try database.write(change)
}

private let emmaID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
private let noahID = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!

// MARK: - ProfileManager

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct ProfileManagerObservationTests {
    @Test
    func outsideInsertReloadsProfilesAndSendsAChange() async throws {
        let manager = ProfileManager()
        var changes = manager.changes().makeAsyncIterator()

        try writeOutside { db in
            try Profile.insert { Profile(id: emmaID, name: "Emma", birthday: testBirthday) }.execute(db)
        }

        _ = await changes.next()
        #expect(manager.profiles.map(\.id) == [emmaID])
    }

    @Test
    func outsideDeleteReloadsProfilesAndSendsAChange() async throws {
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        var changes = manager.changes().makeAsyncIterator()
        // The change from addProfile can still be on its way. Wait for a state with Emma.
        #expect(manager.profiles.count == 1)

        try writeOutside { db in
            try Profile.find(emmaID).delete().execute(db)
        }

        #expect(await eventually { manager.profiles.isEmpty })
        _ = await changes.next()
    }

    @Test
    func everySubscriberGetsTheChange() async throws {
        let manager = ProfileManager()
        var first = manager.changes().makeAsyncIterator()
        var second = manager.changes().makeAsyncIterator()

        try writeOutside { db in
            try Profile.insert { Profile(id: emmaID, name: "Emma", birthday: testBirthday) }.execute(db)
        }

        _ = await first.next()
        _ = await second.next()
    }

    /// The observation starts before the first load. GRDB sends no initial value, so a sync
    /// commit just after the first load must still reach the observation.
    @Test
    func aCommitDuringInitIsObserved() async throws {
        let manager = try ProfileManager(afterObservationStart: {
            try writeOutside { db in
                try Profile.insert { Profile(id: emmaID, name: "Emma", birthday: testBirthday) }.execute(db)
            }
        })
        let received = Flag()
        let task = Task { [changes = manager.changes()] in
            for await _ in changes {
                received.value = true
                return
            }
        }
        defer { task.cancel() }

        #expect(await eventually { received.value })
        #expect(manager.profiles.map(\.id) == [emmaID])
    }
}

@MainActor
private final class Flag {
    var value = false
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
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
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

        #expect(await eventually { model.state.brushingEventCount == 14 })
        #expect(model.state.currentStreak == 7)
        #expect(model.state.todayBrushCount == 2)
        #expect(!model.state.showStreakMilestone)
        #expect(!model.state.showConfetti)
        #expect(model.state.streakMilestoneMessage == nil)
        #expect(manager.milestoneRecord(for: emmaID) == .none)
    }

    @Test
    func outsideProfileEditUpdatesTheName() async throws {
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = ProfileDetailViewModel(profileManager: manager, profileId: emmaID, photoService: FakePhotoService())
        model.viewAppeared()

        try writeOutside { db in
            try Profile.find(emmaID).update { $0.name = "Emma B" }.execute(db)
        }

        #expect(await eventually { model.state.profileName == "Emma B" })
    }

    @Test
    func historyAndShopRefreshOnAnOutsideChange() async throws {
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let history = BrushingHistoryViewModel(profileManager: manager, profileId: emmaID, photoService: FakePhotoService())
        let shop = RewardsShopViewModel(profileManager: manager, profileId: emmaID)

        try writeOutside { db in
            try BrushingEvent.insert { BrushingEvent(profileID: emmaID, timestamp: testNow) }.execute(db)
            try TokenLedgerEntry.insert {
                TokenLedgerEntry(profileID: emmaID, amount: 4, reason: .brushSession, timestamp: testNow)
            }
            .execute(db)
        }

        #expect(await eventually { history.state.totalCount == 1 })
        #expect(await eventually { shop.state.tokenBalance == 4 })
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
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        manager.addProfile(Profile(id: noahID, name: "Noah", birthday: testBirthday))
        let scheduler = FakeNotificationScheduler()
        let sync = ReminderSync(profileManager: manager, notificationScheduler: scheduler)
        sync.start()
        // Let the changes from the two inserts arrive. They change no reminder.
        for _ in 0..<50 { await Task.yield() }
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

        #expect(await eventually { scheduler.rescheduleAllCallCount == 1 })
        withExtendedLifetime(sync) {}
    }

    @Test
    func profileDeleteReschedules() async throws {
        let (_, scheduler, sync) = await makeSync()

        try writeOutside { db in
            try Profile.find(noahID).delete().execute(db)
        }

        #expect(await eventually { scheduler.rescheduleAllCallCount == 1 })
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

        #expect(await eventually { scheduler.rescheduleAllCallCount == 2 })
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
        #expect(await eventually { scheduler.rescheduleAllCallCount == 2 })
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

        #expect(await eventually { scheduler.rescheduleAllCallCount >= 1 })
        for _ in 0..<50 { await Task.yield() }

        #expect(scheduler.rescheduleAllCallCount == 1)
        withExtendedLifetime(sync) {}
    }
}
