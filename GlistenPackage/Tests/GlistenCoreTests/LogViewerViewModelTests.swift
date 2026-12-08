//
//  LogViewerViewModelTests.swift
//  GlistenTests
//

#if DEBUG_MENU
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

private func logLine(
    _ seconds: TimeInterval,
    _ level: AppLogEntry.Level = .notice,
    _ category: String = "sync",
    message: String = "Line"
) -> AppLogEntry {
    AppLogEntry(date: testNow.addingTimeInterval(seconds), level: level, category: category, message: message)
}

struct LogViewerCalculationsTests {
    @Test func newestFirstSortsByDateAndKeepsTheStoreOrderForTheSameDate() {
        let entries = [logLine(-5, message: "a"), logLine(0, message: "b"), logLine(0, message: "c"), logLine(-9, message: "d")]

        let result = LogViewerCalculations.newestFirst(entries, limit: 10)

        #expect(result.entries.map(\.message) == ["c", "b", "a", "d"])
        #expect(result.dropped == 0)
    }

    @Test func newestFirstKeepsTheNewestLinesUpToTheLimit() {
        let entries = (0..<5).map { logLine(TimeInterval($0), message: "\($0)") }

        let result = LogViewerCalculations.newestFirst(entries, limit: 3)

        #expect(result.entries.map(\.message) == ["4", "3", "2"])
        #expect(result.dropped == 2)
    }

    @Test func theTailKeepsTheNewestLinesInOrderAndCountsTheDroppedLines() {
        var tail = AppLogTail(limit: 3)
        for index in 0..<7 {
            tail.append(logLine(TimeInterval(index), message: "\(index)"))
        }

        #expect(tail.entries.map(\.message) == ["4", "5", "6"])
        #expect(tail.droppedCount == 4)
    }

    @Test func aTailThatIsNotFullDropsNothing() {
        var tail = AppLogTail(limit: 3)
        tail.append(logLine(0, message: "a"))
        tail.append(logLine(1, message: "b"))

        #expect(tail.entries.map(\.message) == ["a", "b"])
        #expect(tail.droppedCount == 0)
    }

    @Test func matchesChecksTheCategoryTheLevelAndTheSearch() {
        let line = logLine(0, .error, "database", message: "The write failed.")

        #expect(LogViewerCalculations.matches(line, category: nil, minimumLevel: .debug, searchText: ""))
        #expect(LogViewerCalculations.matches(line, category: "database", minimumLevel: .error, searchText: "WRITE"))
        #expect(LogViewerCalculations.matches(line, category: nil, minimumLevel: .debug, searchText: " datab "))
        #expect(!LogViewerCalculations.matches(line, category: "sync", minimumLevel: .debug, searchText: ""))
        #expect(!LogViewerCalculations.matches(line, category: nil, minimumLevel: .fault, searchText: ""))
        #expect(!LogViewerCalculations.matches(line, category: nil, minimumLevel: .debug, searchText: "push"))
    }

    @Test func categoriesAreSortedAndUnique() {
        let entries = [logLine(0, .notice, "sync"), logLine(1, .notice, "CloudKit"), logLine(2, .notice, "sync")]

        #expect(LogViewerCalculations.categories(of: entries) == ["CloudKit", "sync"])
    }

    @Test func fullTimeTextUsesTheCalendarTimeZoneAndMilliseconds() {
        let date = testNow.addingTimeInterval(2.123)

        #expect(LogViewerCalculations.fullTimeText(date, calendar: testCalendar) == "2026-11-10 10:40:02.123")
        #expect(LogViewerCalculations.fullTimeText(date, calendar: .fixed("America/New_York"))
            == "2026-11-10 05:40:02.123")
    }

    @Test(arguments: [
        (0.0, "0 s ago"),
        (59.0, "59 s ago"),
        (60.0, "1 min ago"),
        (3_599.0, "59 min ago"),
        (7_200.0, "2 h ago"),
        (-5.0, "0 s ago")
    ])
    func relativeTimeText(secondsAgo: TimeInterval, expected: String) {
        let text = LogViewerCalculations.relativeTimeText(testNow.addingTimeInterval(-secondsAgo), now: testNow)

        #expect(text == expected)
    }
}

@Suite(.dependencies {
    $0.calendar = testCalendar
})
@MainActor
struct LogViewerViewModelTests {
    private struct ReadError: Error, LocalizedError {
        var errorDescription: String? { "store closed" }
    }

    @Test func taskLoadsTheLinesNewestFirst() async {
        let store = FakeAppLogStore(entries: [logLine(0, message: "old"), logLine(5, message: "new")])
        let viewModel = LogViewerViewModel(store: store)

        await viewModel.task()

        #expect(viewModel.state.entries.map(\.message) == ["new", "old"])
        #expect(viewModel.state.rows.map(\.id) == [0, 1])
        #expect(viewModel.state.droppedCount == 0)
        #expect(!viewModel.state.isLoading)
        #expect(store.readCount == 1)
    }

    @Test func theLinesOverTheLimitAreDroppedAndCounted() async {
        let count = LogViewerCalculations.lineLimit + 2
        let store = FakeAppLogStore(entries: (0..<count).map { logLine(TimeInterval($0), message: "\($0)") })
        let viewModel = LogViewerViewModel(store: store)

        await viewModel.task()

        #expect(viewModel.state.entries.count == LogViewerCalculations.lineLimit)
        #expect(viewModel.state.entries.first?.message == "\(count - 1)")
        #expect(viewModel.state.entries.last?.message == "2")
        #expect(viewModel.state.droppedCount == 2)
    }

    @Test func refreshAndPullReadTheStoreAgain() async {
        let store = FakeAppLogStore(entries: [logLine(0, message: "first")])
        let viewModel = LogViewerViewModel(store: store)
        await viewModel.task()

        store.setResult(.success([logLine(0, message: "first"), logLine(1, message: "second")]))
        await viewModel.refreshButtonTapped()
        #expect(viewModel.state.entries.map(\.message) == ["second", "first"])

        store.setResult(.success([logLine(2, message: "third")]))
        await viewModel.pulledToRefresh()
        #expect(viewModel.state.entries.map(\.message) == ["third"])
        #expect(store.readCount == 3)
    }

    @Test func theFiltersAndTheSearchChangeTheRows() async {
        let store = FakeAppLogStore(entries: [
            logLine(0, .debug, "SQL", message: "SELECT 1"),
            logLine(1, .notice, "sync", message: "Sync fetch ended."),
            logLine(2, .error, "sync", message: "Push registration failed.")
        ])
        let viewModel = LogViewerViewModel(store: store)
        await viewModel.task()

        viewModel.categorySelected("sync")
        #expect(viewModel.state.rows.map(\.entry.message) == ["Push registration failed.", "Sync fetch ended."])

        viewModel.minimumLevelSelected(.error)
        #expect(viewModel.state.rows.map(\.entry.message) == ["Push registration failed."])

        viewModel.categorySelected(nil)
        viewModel.minimumLevelSelected(.debug)
        viewModel.searchTextChanged("select")
        #expect(viewModel.state.rows.map(\.entry.message) == ["SELECT 1"])
        #expect(viewModel.state.rows.map(\.id) == [2])
        #expect(viewModel.state.categories == ["SQL", "sync"])
    }

    @Test func theTimeStyleChangesTheTimeText() async {
        let line = logLine(-90)
        let viewModel = LogViewerViewModel(store: FakeAppLogStore(entries: [line]))

        #expect(viewModel.state.timeText(for: line, now: testNow) == "2026-11-10 10:38:30.000")

        viewModel.timeStyleSelected(.relative)
        #expect(viewModel.state.timeText(for: line, now: testNow) == "1 min ago")
    }

    @Test func aFailedReadKeepsTheLinesShowsTheReasonAndLogsIt() async throws {
        let store = FakeAppLogStore(entries: [logLine(0, message: "kept")])
        let recorder = LogRecorder()
        let viewModel = withDependencies { $0.glistenLog = recorder.log } operation: {
            LogViewerViewModel(store: store)
        }
        await viewModel.task()

        store.setResult(.failure(ReadError()))
        await viewModel.refreshButtonTapped()

        #expect(viewModel.state.entries.map(\.message) == ["kept"])
        #expect(viewModel.state.errorMessage == "The log could not be read: store closed")
        let entry = try #require(recorder.entries.first)
        #expect(recorder.entries.count == 1)
        #expect(entry.level == .error)
        #expect(entry.message == "The app log could not be read.")

        store.setResult(.success([logLine(1, message: "back")]))
        await viewModel.refreshButtonTapped()
        #expect(viewModel.state.errorMessage == nil)
    }

    @Test func aCategoryThatIsGoneAfterARefreshShowsAllCategories() async {
        let store = FakeAppLogStore(entries: [logLine(0, .notice, "photos")])
        let viewModel = LogViewerViewModel(store: store)
        await viewModel.task()
        viewModel.categorySelected("photos")

        store.setResult(.success([logLine(1, .notice, "sync")]))
        await viewModel.refreshButtonTapped()

        #expect(viewModel.state.category == nil)
        #expect(viewModel.state.rows.count == 1)
    }
}
#endif
