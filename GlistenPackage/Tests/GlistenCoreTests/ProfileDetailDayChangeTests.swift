//
//  ProfileDetailDayChangeTests.swift
//  GlistenTests
//

import Clocks
import ConcurrencyExtras
import Dependencies
import DependenciesTestSupport
import Foundation
import Synchronization
import Testing
@testable import GlistenCore

// MARK: - Helpers

/// A date that a test moves. Give it to `date` with `DateGenerator { clock.now }`.
private final class DayClock: Sendable {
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

private func day(_ offset: Int, hour: Int) -> Date {
    let start = utcCalendar.startOfDay(for: referenceNow)
    let day = utcCalendar.date(byAdding: .day, value: offset, to: start)!
    return utcCalendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
}

// MARK: - Tests

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    try $0.bootstrapDatabase()
    $0.calendar = utcCalendar
})
struct ProfileDetailDayChangeTests {
    /// A profile whose birthday is not near the reference date.
    private func makeProfile(birthday: Date = day(-100, hour: 0)) -> Profile {
        let profile = Profile(id: UUID(-1001), name: "Emma", birthday: birthday)
        insertProfile(profile)
        return profile
    }

    /// Adds two brushes on each earlier day of the range and two brushes today.
    private func addBrushes(_ offsets: ClosedRange<Int>, to profile: Profile) {
        for offset in offsets {
            for hour in [8, 9] {
                insertEvent(BrushingEvent(
                    id: testID(site: 1, day: offset, hour: hour),
                    profileID: profile.id,
                    timestamp: day(offset, hour: hour)
                ))
            }
        }
    }

    private func makeViewModel(
        _ profile: Profile,
        clock: DayClock,
        signal: ControlledRefreshSignal
    ) -> ProfileDetailViewModel {
        withDependencies {
            $0.date = DateGenerator { clock.now }
            $0.refreshSignal = signal.dependency
            $0.continuousClock = ImmediateClock()
        } operation: {
            ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
        }
    }

    /// Runs `task()` as the view does, and waits until its listener can get a signal. The
    /// caller cancels the task.
    private func startTask(
        _ viewModel: ProfileDetailViewModel,
        signal: ControlledRefreshSignal
    ) async throws -> Task<Void, Never> {
        let task = Task { await viewModel.task() }
        try await nextValue(of: signal.starts)
        return task
    }

    @Test func signalAfterMidnightRefreshesDayBasedState() async throws {
        let profile = makeProfile()
        addBrushes(-2 ... 0, to: profile)
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(profile, clock: clock, signal: signal)
        let task = try await startTask(viewModel, signal: signal)
        defer { task.cancel() }

        #expect(viewModel.state.todayBrushCount == 2)
        #expect(viewModel.state.currentStreak == 3)
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Brush Again Anyway")
        #expect(viewModel.todayBrushingEvents.count == 2)

        clock.set(day(1, hour: 0) + 60)
        signal.send()
        try await waitUntil { viewModel.state.todayBrushCount == 0 }

        #expect(viewModel.state.todayBrushCount == 0)
        #expect(viewModel.state.currentStreak == 3)
        #expect(viewModel.state.todayPrompt?.title == "Brush to continue your 3-day streak")
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Start Brushing")
        #expect(viewModel.todayBrushingEvents.isEmpty)
        #expect(viewModel.previousBrushingEvents.count == ProfileDetailViewModel.Constants.recentBrushingEventsLimit)
        #expect(viewModel.previousBrushingEvents.first?.timestamp == day(0, hour: 9))
    }

    /// A pager page off the screen stops listening. When it shows again, `task()` refreshes first.
    @Test func taskAfterADateChangeRefreshesDayBasedState() async throws {
        let profile = makeProfile()
        addBrushes(-2 ... 0, to: profile)
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(profile, clock: clock, signal: signal)
        let first = try await startTask(viewModel, signal: signal)
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Brush Again Anyway")
        first.cancel()
        try await waitForEnd(of: first)

        clock.set(day(1, hour: 0) + 60)
        let second = try await startTask(viewModel, signal: signal)
        defer { second.cancel() }

        #expect(viewModel.state.todayBrushCount == 0)
        #expect(viewModel.state.currentStreak == 3)
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Start Brushing")
        #expect(viewModel.todayBrushingEvents.isEmpty)
        #expect(viewModel.previousBrushingEvents.first?.timestamp == day(0, hour: 9))
    }

    /// A page next to the selected page can stay alive, so the pager refreshes it when it
    /// becomes the selected page.
    @Test func pageSelectedAfterADateChangeRefreshesDayBasedState() {
        let profile = makeProfile()
        addBrushes(-2 ... 0, to: profile)
        let clock = DayClock(day(0, hour: 10))
        let viewModel = makeViewModel(profile, clock: clock, signal: ControlledRefreshSignal())
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Brush Again Anyway")

        clock.set(day(1, hour: 0) + 60)
        viewModel.pageSelected()

        #expect(viewModel.state.todayBrushCount == 0)
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Start Brushing")
    }

    @Test func signalTwoDaysLaterShowsTheStreakKeeperPrompt() async throws {
        let profile = makeProfile()
        addBrushes(-2 ... 0, to: profile)
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(profile, clock: clock, signal: signal)
        let task = try await startTask(viewModel, signal: signal)
        defer { task.cancel() }
        #expect(viewModel.state.streakKeeperPrompt == nil)

        clock.set(day(2, hour: 7))
        signal.send()
        try await waitUntil { viewModel.state.currentStreak == 0 }

        #expect(viewModel.state.currentStreak == 0)
        #expect(viewModel.state.streakKeeperPrompt?.title == "Your 3-day streak broke")
    }

    /// SwiftUI cancels the task when the view goes away. The listener then ends, and the task
    /// does not keep the view model alive.
    @Test func aCancelEndsTheListener() async throws {
        let profile = makeProfile()
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        var viewModel: ProfileDetailViewModel? = makeViewModel(profile, clock: clock, signal: signal)
        weak let weakViewModel = viewModel
        let task = try await startTask(try #require(viewModel), signal: signal)
        #expect(signal.listenerCount == 1)

        task.cancel()
        try await waitForEnd(of: task)
        try await nextValue(of: signal.terminations)

        #expect(signal.terminationCount == 1)
        viewModel = nil
        #expect(weakViewModel == nil)
    }

    @Test func signalOnTheBirthdayShowsTheBirthdayMessage() async throws {
        let birthday = utcCalendar.date(byAdding: .year, value: -7, to: day(1, hour: 0))!
        let profile = makeProfile(birthday: birthday)
        let clock = DayClock(day(0, hour: 23))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(profile, clock: clock, signal: signal)
        let task = try await startTask(viewModel, signal: signal)
        defer { task.cancel() }
        #expect(viewModel.state.isBirthday == false)
        #expect(viewModel.state.statusMessages.contains { $0.id == "birthday" } == false)

        clock.set(day(1, hour: 0) + 60)
        signal.send()
        try await waitUntil { viewModel.state.isBirthday }

        #expect(viewModel.state.isBirthday)
        #expect(viewModel.state.statusMessages.first?.text == "Happy Birthday, Emma!")
    }
}

// MARK: - Thumbnail delay

// The suite does not set `date` or `continuousClock`. The view model captures them at init.
@MainActor
@Suite(.serialized, .dependencies {
    $0.uuid = .incrementing
    try $0.bootstrapDatabase()
    $0.calendar = utcCalendar
})
struct ProfileDetailThumbnailDelayTests {
    /// The thumbnails load 0.4 s after the first appearance, so the screen shows first.
    @Test func taskLoadsTheThumbnailsAfterTheDelay() async throws {
        try await withMainSerialExecutor {
            let profile = Profile(id: UUID(-1), name: "Emma", birthday: day(-100, hour: 0))
            insertProfile(profile)
            let clock = TestClock()
            let viewModel = withDependencies {
                $0.date.now = day(0, hour: 10)
                $0.continuousClock = clock
            } operation: {
                ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
            }
            let task = Task { await viewModel.task() }

            await clock.advance(by: .milliseconds(399))
            #expect(!viewModel.state.shouldLoadThumbnails)
            await clock.advance(by: .milliseconds(1))
            #expect(viewModel.state.shouldLoadThumbnails)

            task.cancel()
            try await waitForEnd(of: task)
        }
    }

    /// A quick swipe in the pager can cancel the task during the delay. The thumbnails then
    /// stay off and the listener ends. The next task starts again and loads them.
    @Test func aCancelDuringTheThumbnailDelayLeavesTheThumbnailsOff() async throws {
        try await withMainSerialExecutor {
            let profile = Profile(id: UUID(-1), name: "Emma", birthday: day(-100, hour: 0))
            insertProfile(profile)
            let clock = TestClock()
            let signal = ControlledRefreshSignal()
            let viewModel = withDependencies {
                $0.date.now = day(0, hour: 10)
                $0.continuousClock = clock
                $0.refreshSignal = signal.dependency
            } operation: {
                ProfileDetailViewModel(profileId: profile.id, photoService: FakePhotoService())
            }

            let first = Task { await viewModel.task() }
            await clock.advance(by: .milliseconds(200))
            first.cancel()
            try await waitForEnd(of: first)
            try await nextValue(of: signal.terminations)
            #expect(!viewModel.state.shouldLoadThumbnails)
            #expect(signal.terminationCount == 1)

            let second = Task { await viewModel.task() }
            await clock.advance(by: .milliseconds(400))
            #expect(viewModel.state.shouldLoadThumbnails)
            #expect(signal.listenerCount == 2)

            second.cancel()
            try await waitForEnd(of: second)
        }
    }
}

// MARK: - Live notification stream

@Suite struct RefreshSignalNotificationTests {
    @Test func postedNotificationYieldsASignalAndTheObserverEndsWithTheStream() async {
        let center = NotificationCenter()
        let name = Notification.Name("RefreshSignalNotificationTests")
        let stream = RefreshSignal.notificationStream(names: [name, .NSCalendarDayChanged], center: center)

        center.post(name: name, object: nil)
        var iterator = stream.makeAsyncIterator()
        let first: Void? = await iterator.next()
        #expect(first != nil)

        center.post(name: .NSCalendarDayChanged, object: nil)
        let second: Void? = await iterator.next()
        #expect(second != nil)
    }

    @Test func liveNamesIncludeTheDayChange() {
        #expect(RefreshSignal.liveNotificationNames.contains(.NSCalendarDayChanged))
        #expect(RefreshSignal.liveNotificationNames.contains(.NSSystemClockDidChange))
        #expect(RefreshSignal.liveNotificationNames.contains(.NSSystemTimeZoneDidChange))
    }
}
