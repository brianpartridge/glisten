//
//  DebugMenuViewModel+Diagnostics.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import Foundation

extension DebugMenuViewModel {
    /// Pushes the log screen. It does nothing with no log store.
    public func appLogButtonTapped() {
        guard let logStore else { return }
        logViewerViewModel = LogViewerViewModel(store: logStore)
    }

    /// The diagnostics values that the push rows show. A change to one updates the rows.
    private struct PushSnapshot: Equatable, Sendable {
        var registration: PushDiagnostics.Registration?
        var lastNotificationReceived: Date?
        var lastNotification: RemoteNotificationSummary?
        var notificationCount: Int
    }

    private static func pushSnapshot(_ diagnostics: PushDiagnostics) -> PushSnapshot {
        PushSnapshot(
            registration: diagnostics.registration,
            lastNotificationReceived: diagnostics.lastNotificationReceived,
            lastNotification: diagnostics.lastNotification,
            notificationCount: diagnostics.notificationCount
        )
    }

    /// Fills the push rows, and updates them on each change of the diagnostics.
    func observePushStatus() {
        guard let pushDiagnostics else {
            state.pushRows = []
            return
        }
        state.pushRows = Self.pushRows(Self.pushSnapshot(pushDiagnostics), calendar: calendar)
        pushStatusTask = Task { [weak self] in
            for await snapshot in Observations({ Self.pushSnapshot(pushDiagnostics) }) {
                guard let self else { return }
                self.state.pushRows = Self.pushRows(snapshot, calendar: self.calendar)
            }
        }
    }

    /// For example "Dec 7, 2026 at 1:45:02 PM", with seconds, in the calendar's time zone and
    /// locale. A push and a fetch can be seconds apart.
    static func secondsText(_ date: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .standard)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? Locale(identifier: "en_US_POSIX")
        return date.formatted(style)
    }

    private static func pushRows(_ snapshot: PushSnapshot, calendar: Calendar) -> [ViewState.SyncRow] {
        typealias Row = ViewState.SyncRow
        let registration = switch snapshot.registration {
        case nil: "Not Registered"
        case .registered: "Registered"
        case .failed(let reason): "Failed: \(reason)"
        }
        var lastPush = "None"
        if let date = snapshot.lastNotificationReceived {
            lastPush = secondsText(date, calendar: calendar)
            if let summary = snapshot.lastNotification {
                lastPush += ", \(summary.kindText)"
            }
        }
        return [
            Row(label: "Push Registration", value: registration),
            Row(label: "Last Push", value: lastPush),
            Row(label: "Push Count", value: "\(snapshot.notificationCount)")
        ]
    }
}
#endif
