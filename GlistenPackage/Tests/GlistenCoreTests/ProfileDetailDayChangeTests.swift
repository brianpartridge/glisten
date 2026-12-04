//
//  ProfileDetailDayChangeTests.swift
//  GlistenTests
//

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

/// A refresh signal that the test controls. It counts the listeners and their ends.
private final class ControlledRefreshSignal: Sendable {
    private struct State {
        var continuations: [AsyncStream<Void>.Continuation] = []
        var terminations = 0
    }

    private let state = Mutex(State())
    private let ended = AsyncStream.makeStream(of: Void.self)

    /// Gives one value each time a listener ends, so a test can wait for the end.
    var terminations: AsyncStream<Void> {
        ended.stream
    }

    var listenerCount: Int {
        state.withLock { $0.continuations.count }
    }

    var terminationCount: Int {
        state.withLock { $0.terminations }
    }

    var dependency: RefreshSignal {
        RefreshSignal { [self] in
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
            continuation.onTermination = { [self] _ in
                state.withLock { $0.terminations += 1 }
                ended.continuation.yield()
            }
            state.withLock { $0.continuations.append(continuation) }
            return stream
        }
    }

    func send() {
        for continuation in state.withLock({ $0.continuations }) {
            continuation.yield()
        }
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
@Suite(.timeLimit(.minutes(1)), .dependencies {
    try $0.bootstrapDatabase()
    $0.calendar = utcCalendar
})
struct ProfileDetailDayChangeTests {
    /// A profile whose birthday is not near the reference date.
    private func makeProfile(_ manager: ProfileManager, birthday: Date = day(-100, hour: 0)) -> Profile {
        let profile = Profile(name: "Emma", birthday: birthday)
        manager.addProfile(profile)
        return profile
    }

    /// Adds two brushes on each earlier day of the range and two brushes today.
    private func addBrushes(_ offsets: ClosedRange<Int>, to profile: Profile, in manager: ProfileManager) {
        for offset in offsets {
            for hour in [8, 9] {
                manager.addEvent(BrushingEvent(profileID: profile.id, timestamp: day(offset, hour: hour)))
            }
        }
    }

    private func makeViewModel(
        _ manager: ProfileManager,
        _ profile: Profile,
        clock: DayClock,
        signal: ControlledRefreshSignal
    ) -> ProfileDetailViewModel {
        withDependencies {
            $0.date = DateGenerator { clock.now }
            $0.refreshSignal = signal.dependency
        } operation: {
            ProfileDetailViewModel(profileManager: manager, profileId: profile.id, photoService: FakePhotoService())
        }
    }

    @Test func signalAfterMidnightRefreshesDayBasedState() async {
        let manager = ProfileManager()
        let profile = makeProfile(manager)
        addBrushes(-2 ... 0, to: profile, in: manager)
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(manager, profile, clock: clock, signal: signal)
        viewModel.viewAppeared()

        #expect(viewModel.state.todayBrushCount == 2)
        #expect(viewModel.state.currentStreak == 3)
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Brush Again Anyway")
        #expect(viewModel.todayBrushingEvents.count == 2)

        clock.set(day(1, hour: 0) + 60)
        signal.send()
        await waitUntil { viewModel.state.todayBrushCount == 0 }

        #expect(viewModel.state.todayBrushCount == 0)
        #expect(viewModel.state.currentStreak == 3)
        #expect(viewModel.state.todayPrompt?.title == "Brush to continue your 3-day streak")
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Start Brushing")
        #expect(viewModel.todayBrushingEvents.isEmpty)
        #expect(viewModel.previousBrushingEvents.count == ProfileDetailViewModel.Constants.recentBrushingEventsLimit)
        #expect(viewModel.previousBrushingEvents.first?.timestamp == day(0, hour: 9))
    }

    @Test func viewAppearedAfterADateChangeRefreshesDayBasedState() {
        let manager = ProfileManager()
        let profile = makeProfile(manager)
        addBrushes(-2 ... 0, to: profile, in: manager)
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(manager, profile, clock: clock, signal: signal)
        viewModel.viewAppeared()
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Brush Again Anyway")

        clock.set(day(1, hour: 0) + 60)
        viewModel.viewAppeared()

        #expect(viewModel.state.todayBrushCount == 0)
        #expect(viewModel.state.currentStreak == 3)
        #expect(viewModel.state.todayPrompt?.buttonTitle == "Start Brushing")
        #expect(viewModel.todayBrushingEvents.isEmpty)
        #expect(viewModel.previousBrushingEvents.first?.timestamp == day(0, hour: 9))
    }

    @Test func signalTwoDaysLaterShowsTheStreakKeeperPrompt() async {
        let manager = ProfileManager()
        let profile = makeProfile(manager)
        addBrushes(-2 ... 0, to: profile, in: manager)
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(manager, profile, clock: clock, signal: signal)
        viewModel.viewAppeared()
        #expect(viewModel.state.streakKeeperPrompt == nil)

        clock.set(day(2, hour: 7))
        signal.send()
        await waitUntil { viewModel.state.currentStreak == 0 }

        #expect(viewModel.state.currentStreak == 0)
        #expect(viewModel.state.streakKeeperPrompt?.title == "Your 3-day streak broke")
    }

    @Test func secondViewAppearedDoesNotStartASecondListener() async {
        let manager = ProfileManager()
        let profile = makeProfile(manager)
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(manager, profile, clock: clock, signal: signal)

        #expect(signal.listenerCount == 0)
        viewModel.viewAppeared()
        viewModel.viewAppeared()
        viewModel.viewAppeared()

        #expect(signal.listenerCount == 1)
    }

    @Test func listenerDoesNotKeepTheViewModelAliveAndStopsAtDeinit() async {
        let manager = ProfileManager()
        let profile = makeProfile(manager)
        let clock = DayClock(day(0, hour: 10))
        let signal = ControlledRefreshSignal()
        var viewModel: ProfileDetailViewModel? = makeViewModel(manager, profile, clock: clock, signal: signal)
        viewModel?.viewAppeared()
        weak let weakViewModel = viewModel

        viewModel = nil
        #expect(weakViewModel == nil)
        for await _ in signal.terminations { break }
        #expect(signal.terminationCount == 1)
    }

    @Test func signalOnTheBirthdayShowsTheBirthdayMessage() async {
        let manager = ProfileManager()
        let birthday = utcCalendar.date(byAdding: .year, value: -7, to: day(1, hour: 0))!
        let profile = makeProfile(manager, birthday: birthday)
        let clock = DayClock(day(0, hour: 23))
        let signal = ControlledRefreshSignal()
        let viewModel = makeViewModel(manager, profile, clock: clock, signal: signal)
        viewModel.viewAppeared()
        #expect(viewModel.state.isBirthday == false)
        #expect(viewModel.state.statusMessages.contains { $0.id == "birthday" } == false)

        clock.set(day(1, hour: 0) + 60)
        signal.send()
        await waitUntil { viewModel.state.isBirthday }

        #expect(viewModel.state.isBirthday)
        #expect(viewModel.state.statusMessages.first?.text == "Happy Birthday, Emma!")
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
