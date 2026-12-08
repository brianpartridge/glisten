//
//  DebugMenuDiagnosticsTests.swift
//  GlistenTests
//

#if DEBUG_MENU
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct DebugMenuDiagnosticsTests {
    private func makeViewModel(
        pushDiagnostics: PushDiagnostics? = nil,
        logStore: (any AppLogStore)? = nil
    ) -> DebugMenuViewModel {
        DebugMenuViewModel(
            navigationStore: NavigationStore(),
            appVersion: "1.0",
            buildNumber: "1",
            pushDiagnostics: pushDiagnostics,
            logStore: logStore,
            dismiss: {}
        )
    }

    private static func rows(_ viewModel: DebugMenuViewModel) -> [String] {
        viewModel.state.pushRows.map { "\($0.label): \($0.value)" }
    }

    @Test func noDiagnosticsGivesNoPushRows() {
        #expect(makeViewModel().state.pushRows.isEmpty)
    }

    @Test func thePushRowsStartEmpty() {
        let viewModel = makeViewModel(pushDiagnostics: PushDiagnostics())

        #expect(Self.rows(viewModel) == ["Push Registration: Not Registered", "Last Push: None", "Push Count: 0"])
    }

    @Test func thePushRowsFollowTheDiagnostics() async throws {
        let diagnostics = PushDiagnostics()
        let viewModel = makeViewModel(pushDiagnostics: diagnostics)

        diagnostics.registrationSucceeded()
        diagnostics.remoteNotificationReceived(
            RemoteNotificationSummary(cloudKitKind: .database, subscriptionID: "subscription-1"),
            applicationState: .background
        )

        let expected = [
            "Push Registration: Registered",
            "Last Push: Nov 10, 2026 at 10:40:00\u{202F}AM, CloudKit Database",
            "Push Count: 1"
        ]
        try await waitUntil { Self.rows(viewModel) == expected }
    }

    @Test func appLogPushesTheLogScreen() {
        let viewModel = makeViewModel(logStore: FakeAppLogStore())

        viewModel.appLogButtonTapped()

        #expect(viewModel.logViewerViewModel != nil)
    }

    @Test func appLogDoesNothingWithNoStore() {
        let viewModel = makeViewModel()

        viewModel.appLogButtonTapped()

        #expect(viewModel.logViewerViewModel == nil)
    }
}
#endif
