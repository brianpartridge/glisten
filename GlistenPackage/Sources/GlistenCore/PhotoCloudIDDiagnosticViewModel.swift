//
//  PhotoCloudIDDiagnosticViewModel.swift
//  Glisten
//
//  TEMPORARY: spike for issue #96 (Photos cloud identifiers). Remove this file when the
//  design for #96 is chosen. See docs/spikes/96-photo-cloud-identifiers.md.
//

#if DEBUG_MENU
import Foundation
import Observation

// MARK: - ViewModel

@MainActor @Observable
public final class PhotoCloudIDDiagnosticViewModel {
    public struct ViewState: Equatable, Sendable {
        public var report: PhotoCloudIDReport?
        public var isRunning = false
        /// The test case that the copied report names. `nil` is no test case.
        public var testCaseID: String?
        public var testCases: [PhotoCloudIDTestCase] = PhotoCloudIDTestCase.all
        /// Cloud identifiers from the other device: one per line, or a whole pasted report.
        public var resolveInput = ""
        public var statusMessage: String?

        public init() {}
    }

    public var state = ViewState()

    private let service: any PhotoCloudIdentifierService
    private let loadProfiles: @MainActor () -> [PhotoCloudIDProfileInput]
    private let copyToPasteboard: @MainActor (String) -> Void

    public init(
        service: any PhotoCloudIdentifierService,
        loadProfiles: @escaping @MainActor () -> [PhotoCloudIDProfileInput],
        copyToPasteboard: @escaping @MainActor (String) -> Void
    ) {
        self.service = service
        self.loadProfiles = loadProfiles
        self.copyToPasteboard = copyToPasteboard
    }

    /// The view model of the debug menu. It reads the profiles and their newest events
    /// from the manager each time the report runs.
    public convenience init(
        service: any PhotoCloudIdentifierService,
        profileManager: ProfileManager,
        copyToPasteboard: @escaping @MainActor (String) -> Void
    ) {
        self.init(
            service: service,
            loadProfiles: {
                PhotoCloudIDDiagnostic.profileInputs(
                    profiles: profileManager.profiles,
                    events: { profileManager.events(for: $0) }
                )
            },
            copyToPasteboard: copyToPasteboard
        )
    }

    /// Runs the report one time, when the screen first shows.
    public func viewAppeared() async {
        guard state.report == nil else { return }
        await runButtonTapped()
    }

    /// Reads the profiles now and converts their identifiers. It starts a new report, so
    /// the album list, the speed test, and the resolve results are cleared. The report is a
    /// snapshot of one action, so it does not use a fetch wrapper. Run it again after a sync.
    public func runButtonTapped() async {
        guard !state.isRunning else { return }
        state.isRunning = true
        state.statusMessage = nil
        state.report = await makeReport()
        state.isRunning = false
    }

    public func listAllAlbumsButtonTapped() async {
        await run { report in
            var report = report
            report.albums = await PhotoCloudIDDiagnostic.albumList(service: self.service, timings: &report.timings)
            return report
        }
    }

    public func speedTestButtonTapped() async {
        await run { report in
            var report = report
            await PhotoCloudIDDiagnostic.speedTest(service: self.service, timings: &report.timings)
            return report
        }
    }

    public func resolveButtonTapped() async {
        let input = state.resolveInput
        guard !PhotoCloudIDDiagnostic.cloudIDs(inPastedText: input).isEmpty else {
            state.statusMessage = "Paste a cloud ID or a report from the other device first."
            return
        }
        await run { report in
            var report = report
            report.resolved = await PhotoCloudIDDiagnostic.resolve(pastedText: input, service: self.service, timings: &report.timings)
            return report
        }
    }

    public func testCaseSelected(_ id: String?) {
        state.testCaseID = id
    }

    public func copyReportButtonTapped() {
        guard let report = state.report else { return }
        copyToPasteboard(report.text(testCaseID: state.testCaseID))
        state.statusMessage = "Copied the report for \(state.testCaseID ?? "no test case")."
    }

    private func makeReport() async -> PhotoCloudIDReport {
        await PhotoCloudIDDiagnostic.makeReport(profiles: loadProfiles(), service: service)
    }

    /// Runs one step that adds to the report. With no report yet, it makes one first.
    private func run(_ step: (PhotoCloudIDReport) async -> PhotoCloudIDReport) async {
        guard !state.isRunning else { return }
        state.isRunning = true
        state.statusMessage = nil
        let base: PhotoCloudIDReport
        if let existing = state.report {
            base = existing
        } else {
            base = await makeReport()
        }
        state.report = await step(base)
        state.isRunning = false
    }
}
#endif
