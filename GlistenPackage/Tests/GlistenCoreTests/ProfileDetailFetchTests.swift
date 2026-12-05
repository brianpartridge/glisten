//
//  ProfileDetailFetchTests.swift
//  GlistenTests
//
//  The profile screen reads its data with one @Fetch. A write from another writer, for
//  example iCloud sync, updates the screen and never checks for a milestone.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

/// Writes a brush with no `ProfileManager`, as the sync engine does.
@MainActor
private func insertEventOutside(id: UUID, profileID: UUID, timestamp: Date) throws -> UUID {
    @Dependency(\.defaultDatabase) var database
    try database.write { db in
        try BrushingEvent.insert {
            ($0.id, $0.profileID, $0.timestamp)
        } values: {
            (id, profileID, timestamp)
        }
        .execute(db)
    }
    return id
}

@MainActor
private func deleteEventOutside(id: UUID) throws {
    @Dependency(\.defaultDatabase) var database
    try database.write { db in
        try BrushingEvent.find(id).delete().execute(db)
    }
}

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct ProfileDetailFetchTests {
    private func makeViewModel() -> (ProfileManager, Profile, ProfileDetailViewModel) {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let viewModel = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService()
        )
        viewModel.viewAppeared()
        return (manager, profile, viewModel)
    }

    @Test func brushWithoutProfileChangeUpdatesTheState() async throws {
        let (manager, profile, viewModel) = makeViewModel()
        let profilesBefore = manager.profiles
        #expect(viewModel.state.brushingEventCount == 0)

        _ = try insertEventOutside(id: UUID(-1), profileID: profile.id, timestamp: .testDay(0, hour: 8))
        try await viewModel.$activity.load()

        #expect(manager.profiles == profilesBefore)
        #expect(viewModel.state.brushingEventCount == 1)
        #expect(viewModel.state.todayBrushCount == 1)
        #expect(viewModel.state.todayPrompt?.title == "Brush again today to start a streak")
        #expect(viewModel.todayBrushingEvents.count == 1)
        #expect(viewModel.state.showsViewAllActivity)
    }

    @Test func deleteUpdatesTheState() async throws {
        let (_, profile, viewModel) = makeViewModel()
        let id = try insertEventOutside(id: UUID(-1), profileID: profile.id, timestamp: .testDay(-1, hour: 8))
        try await viewModel.$activity.load()
        #expect(viewModel.previousBrushingEvents.count == 1)

        try deleteEventOutside(id: id)
        try await viewModel.$activity.load()

        #expect(viewModel.state.brushingEventCount == 0)
        #expect(viewModel.previousBrushingEvents.isEmpty)
        #expect(!viewModel.state.showsViewAllActivity)
    }

    /// The state updates with no call to `load()`. This is the path that a view uses.
    @Test func stateObservesABrushFromAnotherWriter() async throws {
        let (_, profile, viewModel) = makeViewModel()

        _ = try insertEventOutside(id: UUID(-1), profileID: profile.id, timestamp: .testDay(0, hour: 8))

        try await waitUntil { viewModel.state.brushingEventCount == 1 }
        #expect(viewModel.state.todayBrushCount == 1)
    }

    /// A remote change shows the new streak, but it never checks for a milestone. Only
    /// `brushingCompleted()` and `rewardPurchased()` check.
    @Test func remoteStreakShowsNoCelebrationUntilALocalBrush() async throws {
        let (manager, profile, viewModel) = makeViewModel()

        for offset in -3 ... -1 {
            for hour in [8, 20] {
                // One id for each day and hour, for example UUID(-308) for day -3 at 8.
                _ = try insertEventOutside(
                    id: UUID(-(100 * -offset + hour)),
                    profileID: profile.id,
                    timestamp: .testDay(offset, hour: hour)
                )
            }
        }
        try await viewModel.$activity.load()

        #expect(viewModel.state.currentStreak == 3)
        #expect(viewModel.state.streakMilestoneMessage == nil)
        #expect(!viewModel.state.showStreakMilestone)
        #expect(!viewModel.state.showConfetti)
        #expect(milestoneRecord(for: profile.id) == .none)

        insertEvent(BrushingEvent(profileID: profile.id, timestamp: .testDay(0, hour: 8)))
        viewModel.brushingCompleted()

        #expect(viewModel.state.streakMilestoneMessage == StreakMilestoneCalculations.message(for: 3))
        #expect(milestoneRecord(for: profile.id).milestone == 3)
    }

    /// The milestone check reads the events in its own write transaction
    /// (`StreakMilestoneWrites.evaluate`), so it sees the brush that was just saved, also before
    /// the fetch value arrives.
    @Test func brushingCompletedSeesTheNewBrushBeforeTheFetch() throws {
        let (_, profile, viewModel) = makeViewModel()
        for offset in -2 ... -1 {
            for hour in [8, 20] {
                insertEvent(BrushingEvent(profileID: profile.id, timestamp: .testDay(offset, hour: hour)))
            }
        }
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: .testDay(0, hour: 8)))
        insertEvent(BrushingEvent(profileID: profile.id, timestamp: .testDay(0, hour: 9)))

        viewModel.brushingCompleted()

        #expect(viewModel.state.streakMilestoneMessage == StreakMilestoneCalculations.message(for: 3))
    }

    @Test func summaryComputesTheDayBasedState() throws {
        let profile = Profile(name: "Emma", birthday: testBirthday)
        let events = [
            BrushingEvent(profileID: profile.id, timestamp: .testDay(0, hour: 8)),
            BrushingEvent(profileID: profile.id, timestamp: .testDay(-1, hour: 20)),
            BrushingEvent(profileID: profile.id, timestamp: .testDay(-1, hour: 8))
        ]
        let summary = ProfileDetailViewModel.summary(
            profile: profile,
            events: events,
            tokenBalance: 4,
            albumAvailability: nil,
            now: testNow,
            calendar: testCalendar
        )
        #expect(summary.brushingEventCount == 3)
        #expect(summary.todayBrushCount == 1)
        #expect(summary.currentStreak == 1)
        #expect(summary.tokenBalance == 4)
        #expect(summary.todayBrushingEvents.map(\.id) == [events[0].id])
        #expect(summary.previousBrushingEvents.map(\.id) == [events[1].id, events[2].id])
        #expect(summary.statusMessages.isEmpty)
        #expect(summary.tipParameters == .init(brushingEventCount: 3, hasReminders: false))
    }

    @Test func summaryTipParametersReadTheReminders() {
        var profile = Profile(name: "Emma", birthday: testBirthday)
        profile.brushingReminder.eveningEnabled = true
        let summary = ProfileDetailViewModel.summary(
            profile: profile,
            events: [],
            tokenBalance: 0,
            albumAvailability: nil,
            now: testNow,
            calendar: testCalendar
        )
        #expect(summary.tipParameters == .init(brushingEventCount: 0, hasReminders: true))
    }

    /// The tip parameters come from the fetch, so a brush from another device also updates
    /// them. The view sends them with `tipParametersChanged()`.
    @Test func remoteBrushUpdatesTheTipParameters() async throws {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        var sent: [ProfileDetailViewModel.ViewState.TipParameters] = []
        let viewModel = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService(),
            onUpdateTipParameters: { sent.append(.init(brushingEventCount: $0, hasReminders: $1)) }
        )
        #expect(viewModel.state.tipParameters == .init(brushingEventCount: 0, hasReminders: false))

        viewModel.viewAppeared()
        #expect(sent.isEmpty)

        _ = try insertEventOutside(id: UUID(-1), profileID: profile.id, timestamp: .testDay(0, hour: 8))
        try await waitUntil { viewModel.state.tipParameters?.brushingEventCount == 1 }
        viewModel.tipParametersChanged()

        #expect(sent == [.init(brushingEventCount: 1, hasReminders: false)])
    }

    @Test func tipParametersChangedSendsNothingWithNoProfile() {
        var sent = 0
        let viewModel = ProfileDetailViewModel(
            profileManager: ProfileManager(),
            profileId: UUID(-1),
            photoService: FakePhotoService(),
            onUpdateTipParameters: { _, _ in sent += 1 }
        )

        viewModel.tipParametersChanged()

        #expect(viewModel.state.tipParameters == nil)
        #expect(sent == 0)
    }
}
