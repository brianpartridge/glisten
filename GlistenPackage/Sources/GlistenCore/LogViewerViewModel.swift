//
//  LogViewerViewModel.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import Dependencies
import Foundation

// MARK: - Calculations

public enum LogViewerCalculations {
    /// The most lines that the screen keeps. A Debug build traces each SQL statement, so one
    /// launch can have many more.
    public static let lineLimit = 5_000

    /// The newest `limit` entries, newest first, and the count of older entries that were
    /// dropped. Entries with the same date keep their store order, newest last in the store.
    public static func newestFirst(_ entries: [AppLogEntry], limit: Int) -> (entries: [AppLogEntry], dropped: Int) {
        let sorted = entries.enumerated()
            .sorted { lhs, rhs in
                lhs.element.date == rhs.element.date
                    ? lhs.offset > rhs.offset
                    : lhs.element.date > rhs.element.date
            }
            .map(\.element)
        return (Array(sorted.prefix(limit)), max(0, sorted.count - limit))
    }

    /// True when the entry passes the filters. A nil category passes each category. The
    /// search ignores case and diacritics, and looks in the message and the category.
    public static func matches(
        _ entry: AppLogEntry,
        category: String?,
        minimumLevel: AppLogEntry.Level,
        searchText: String
    ) -> Bool {
        let search = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return (category == nil || entry.category == category)
            && entry.level >= minimumLevel
            && (search.isEmpty
                || entry.message.localizedStandardContains(search)
                || entry.category.localizedStandardContains(search))
    }

    /// The categories of the entries, sorted, each one time.
    public static func categories(of entries: [AppLogEntry]) -> [String] {
        Set(entries.map(\.category)).sorted()
    }

    /// "2026-12-07 13:45:02.123" in the calendar's time zone.
    public static func fullTimeText(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter.string(from: date)
    }

    /// "12 s ago", "3 min ago", or "2 h ago", from `now`. A date after `now` gives "0 s ago".
    public static func relativeTimeText(_ date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "\(seconds) s ago" }
        if seconds < 3_600 { return "\(seconds / 60) min ago" }
        return "\(seconds / 3_600) h ago"
    }
}

// MARK: - ViewModel

/// The debug menu screen that shows the app log lines since this launch, newest first.
/// It is `Hashable` by identity, for `navigationDestination(item:)`.
@MainActor @Observable
public final class LogViewerViewModel: Hashable {
    public nonisolated static func == (lhs: LogViewerViewModel, rhs: LogViewerViewModel) -> Bool {
        lhs === rhs
    }

    public nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }

    public struct ViewState: Equatable, Sendable {
        public enum TimeStyle: String, CaseIterable, Sendable {
            case full = "Full"
            case relative = "Relative"
        }

        /// One shown line. The id is its place in `entries`, so it is the same while the
        /// entries do not change.
        public struct Row: Equatable, Sendable, Identifiable {
            public let id: Int
            public let entry: AppLogEntry
        }

        /// All kept lines, newest first, at most `LogViewerCalculations.lineLimit`.
        public var entries: [AppLogEntry] = []
        /// The older lines that the limit dropped.
        public var droppedCount = 0
        /// Nil shows each category.
        public var category: String?
        public var minimumLevel: AppLogEntry.Level = .debug
        public var searchText = ""
        public var timeStyle: TimeStyle = .full
        public var isLoading = false
        public var errorMessage: String?
        /// The calendar of the full time text. The view model sets it from `@Dependency`.
        public var calendar = Calendar(identifier: .gregorian)

        public init() {}

        public var categories: [String] { LogViewerCalculations.categories(of: entries) }

        public var rows: [Row] {
            entries.enumerated()
                .filter { _, entry in
                    LogViewerCalculations.matches(
                        entry,
                        category: category,
                        minimumLevel: minimumLevel,
                        searchText: searchText
                    )
                }
                .map { Row(id: $0.offset, entry: $0.element) }
        }

        /// The time text of a line. `now` is the frame date of the view, for the relative style.
        public func timeText(for entry: AppLogEntry, now: Date) -> String {
            switch timeStyle {
            case .full: LogViewerCalculations.fullTimeText(entry.date, calendar: calendar)
            case .relative: LogViewerCalculations.relativeTimeText(entry.date, now: now)
            }
        }
    }

    public var state = ViewState()

    private let store: any AppLogStore
    @ObservationIgnored @Dependency(\.calendar) private var calendar
    @ObservationIgnored @Dependency(\.glistenLog) private var log

    public init(store: any AppLogStore) {
        self.store = store
        state.calendar = calendar
    }

    /// Reads the log one time when the screen shows.
    public func task() async {
        await load()
    }

    public func refreshButtonTapped() async {
        await load()
    }

    public func pulledToRefresh() async {
        await load()
    }

    public func categorySelected(_ category: String?) {
        state.category = category
    }

    public func minimumLevelSelected(_ level: AppLogEntry.Level) {
        state.minimumLevel = level
    }

    public func timeStyleSelected(_ style: ViewState.TimeStyle) {
        state.timeStyle = style
    }

    public func searchTextChanged(_ text: String) {
        state.searchText = text
    }

    /// A failed read keeps the lines of the last good read, shows the reason, and logs it.
    private func load() async {
        guard !state.isLoading else { return }
        state.isLoading = true
        defer { state.isLoading = false }
        do {
            let tail = try await store.entries(limit: LogViewerCalculations.lineLimit)
            let result = LogViewerCalculations.newestFirst(tail.entries, limit: LogViewerCalculations.lineLimit)
            state.entries = result.entries
            state.droppedCount = tail.droppedCount + result.dropped
            state.errorMessage = nil
            if let category = state.category, !state.categories.contains(category) {
                state.category = nil
            }
        } catch {
            log.error(.sync, "The app log could not be read.", error: error)
            state.errorMessage = "The log could not be read: \(error.localizedDescription)"
        }
    }
}
#endif
