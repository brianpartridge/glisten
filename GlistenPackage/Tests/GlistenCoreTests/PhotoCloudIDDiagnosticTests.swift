//
//  PhotoCloudIDDiagnosticTests.swift
//  GlistenTests
//
//  TEMPORARY: tests for the issue #96 spike. Remove with PhotoCloudIDDiagnostic.swift.
//

#if DEBUG_MENU
import Foundation
import Testing
@testable import GlistenCore

struct PhotoErrorTextTests {
    @Test func namesAKnownPhotosCode() {
        let text = PhotoErrorText.describe(domain: "PHPhotosErrorDomain", code: 3201, localIdentifiers: [])
        #expect(text == "PHPhotosErrorDomain 3201 identifierNotFound")
    }

    @Test func listsTheMatchesOfAMultipleMatchError() {
        let text = PhotoErrorText.describe(domain: "PHPhotosErrorDomain", code: 3202, localIdentifiers: ["A", "B"])
        #expect(text == "PHPhotosErrorDomain 3202 multipleIdentifiersFound, 2 matches: A, B")
    }

    @Test func givesNoNameForAnotherDomain() {
        #expect(PhotoErrorText.describe(domain: "NSCocoaErrorDomain", code: 3201, localIdentifiers: []) == "NSCocoaErrorDomain 3201")
    }
}

struct PhotoCloudIDPasteTests {
    @Test func readsEachLineWhenTheTextIsNotAReport() {
        #expect(PhotoCloudIDDiagnostic.cloudIDs(inPastedText: " c1 \n\nc2\nc1\n") == ["c1", "c2"])
    }

    @Test func readsOnlyTheCloudLinesOfAReportAndSkipsErrors() {
        let text = """
        Test case: T2
          Album
            local: L1
            cloud: c1
            back: L1 (same)
          Event 1
            cloud: ERROR PHPhotosErrorDomain 3201 identifierNotFound
        """
        #expect(PhotoCloudIDDiagnostic.cloudIDs(inPastedText: text) == ["c1"])
    }
}

struct PhotoCloudIDProfileInputTests {
    @Test func takesTheAlbumAndTheFiveNewestEventPhotos() {
        let profile = Profile(name: "Ada", birthday: testBirthday, selectedAlbumIdentifier: "album")
        let events = (0..<7).map { index in
            BrushingEvent(
                profileID: profile.id,
                timestamp: testNow.addingTimeInterval(TimeInterval(-index)),
                photoLocalIdentifier: index == 1 ? nil : "p\(index)",
                isStreakKeeper: index == 1
            )
        }

        let inputs = PhotoCloudIDDiagnostic.profileInputs(profiles: [profile]) { id in
            id == profile.id ? events : []
        }

        #expect(inputs == [PhotoCloudIDProfileInput(
            name: "Ada",
            albumLocalID: "album",
            eventPhotoLocalIDs: ["p0", "p2", "p3", "p4", "p5"]
        )])
    }
}

@MainActor
struct PhotoCloudIDReportTests {
    private func makeService(synced: Set<String>? = nil) -> FakePhotoCloudIdentifierService {
        FakePhotoCloudIdentifierService(
            cloudIDsByLocalID: ["album-L": "album-C", "photo-L": "photo-C"],
            syncedLocalIDs: synced,
            itemDescriptions: ["album-L": "album \"Beach\"", "photo-L": "photo"],
            albums: [PhotoAlbumEntry(localID: "album-L", title: "Beach", kind: "user album")],
            newestPhotoIDs: ["photo-L", "gone-L"],
            milliseconds: 2.25
        )
    }

    private let inputs = [
        PhotoCloudIDProfileInput(name: "Ada", albumLocalID: "album-L", eventPhotoLocalIDs: ["photo-L", "gone-L"]),
        PhotoCloudIDProfileInput(name: "Max", albumLocalID: "album-L", eventPhotoLocalIDs: []),
    ]

    @Test func convertsEachKindInOneBatchEachWay() async {
        let service = makeService()
        _ = await PhotoCloudIDDiagnostic.makeReport(profiles: inputs, service: service)

        #expect(service.batchCalls == [["album-L"], ["album-C"], ["photo-L", "gone-L"], ["photo-C"]])
    }

    @Test func showsTheCloudIDTheRoundTripAndTheErrors() async throws {
        let report = await PhotoCloudIDDiagnostic.makeReport(profiles: inputs, service: makeService())

        try #require(report.profiles.count == 2)
        let items = report.profiles[0].items
        try #require(items.count == 3)
        #expect(items[0].label == "Album")
        #expect(items[0].item == "album \"Beach\"")
        #expect(items[0].cloudID == .found("album-C"))
        #expect(items[0].roundTrip == .found("album-L"))
        #expect(items[0].syncedRoundTrip == nil)
        #expect(items[2].label == "Event 2")
        #expect(items[2].item == PhotoCloudIDDiagnostic.notFoundItemText)
        #expect(items[2].cloudID == .failed(FakePhotoCloudIdentifierService.notFoundText))
        #expect(items[2].roundTrip == nil)
        #expect(report.timings.map(\.label) == [
            "Profile albums to cloud", "Profile albums back to local",
            "Event photos to cloud", "Event photos back to local",
        ])
    }

    @Test func addsTheSyncedOnlyRoundTripWhenTheOSHasIt() async throws {
        let report = await PhotoCloudIDDiagnostic.makeReport(profiles: inputs, service: makeService(synced: ["photo-L"]))

        let items = try #require(report.profiles.first?.items)
        try #require(items.count == 3)
        #expect(items[0].syncedRoundTrip == .failed(FakePhotoCloudIdentifierService.notFoundText))
        #expect(items[1].syncedRoundTrip == .found("photo-L"))
        #expect(report.timings.contains { $0.label == "Event photos back, synced only" })
    }

    @Test func reportTextNamesTheTestCaseDeviceAndTime() async {
        let report = await PhotoCloudIDDiagnostic.makeReport(profiles: Array(inputs.prefix(1)), service: makeService())

        #expect(report.text(testCaseID: "T2") == """
        Glisten Photo Cloud ID report (issue #96)
        Test case: T2
        Device: Fake device
        Time: 2026-11-29T10:40:00Z
        Photo access: Full access
        iCloud Photos: Unknown

        Timing:
        - Profile albums to cloud: 1 IDs, 2.2 ms
        - Profile albums back to local: 1 IDs, 2.2 ms
        - Event photos to cloud: 2 IDs, 2.2 ms
        - Event photos back to local: 1 IDs, 2.2 ms

        Profile: Ada
          Album
            local: album-L
            item: album "Beach"
            cloud: album-C
            back: album-L (same)
          Event 1
            local: photo-L
            item: photo
            cloud: photo-C
            back: photo-L (same)
          Event 2
            local: gone-L
            item: not found on this device
            cloud: ERROR PHPhotosErrorDomain 3201 identifierNotFound
        """)
    }

    @Test func roundTripMarksADifferentLocalID() {
        #expect(PhotoCloudIDDiagnostic.roundTripText(.found("B"), localID: "A") == "B (DIFFERENT)")
    }

    @Test func resolvesPastedCloudIDs() async {
        var timings: [PhotoIDTiming] = []
        let results = await PhotoCloudIDDiagnostic.resolve(
            pastedText: "album-C\nunknown-C",
            service: makeService(synced: []),
            timings: &timings
        )

        #expect(results == [
            PhotoCloudIDResolveResult(
                cloudID: "album-C", local: .found("album-L"), item: "album \"Beach\"",
                syncedLocal: .failed(FakePhotoCloudIdentifierService.notFoundText)
            ),
            PhotoCloudIDResolveResult(
                cloudID: "unknown-C", local: .failed(FakePhotoCloudIdentifierService.notFoundText), item: nil,
                syncedLocal: .failed(FakePhotoCloudIdentifierService.notFoundText)
            ),
        ])
        #expect(timings.map(\.count) == [2, 2])
    }
}

@MainActor
struct PhotoCloudIDDiagnosticViewModelTests {
    private func makeViewModel(copied: @escaping @MainActor (String) -> Void = { _ in }) -> PhotoCloudIDDiagnosticViewModel {
        PhotoCloudIDDiagnosticViewModel(
            service: FakePhotoCloudIdentifierService(
                cloudIDsByLocalID: ["album-L": "album-C"],
                albums: [PhotoAlbumEntry(localID: "album-L", title: "Beach", kind: "user album")],
                newestPhotoIDs: ["album-L"]
            ),
            loadProfiles: { [PhotoCloudIDProfileInput(name: "Ada", albumLocalID: "album-L", eventPhotoLocalIDs: [])] },
            copyToPasteboard: copied
        )
    }

    @Test func viewAppearedRunsTheReportOneTime() async {
        let viewModel = makeViewModel()
        await viewModel.viewAppeared()
        await viewModel.listAllAlbumsButtonTapped()
        await viewModel.viewAppeared()

        #expect(viewModel.state.report?.profiles.map(\.name) == ["Ada"])
        #expect(viewModel.state.report?.albums?.map(\.label) == ["\"Beach\""])
        #expect(viewModel.state.isRunning == false)
    }

    @Test func runAgainStartsANewReport() async {
        let viewModel = makeViewModel()
        await viewModel.listAllAlbumsButtonTapped()
        await viewModel.runButtonTapped()

        #expect(viewModel.state.report?.albums == nil)
    }

    @Test func speedTestAddsItsTimes() async {
        let viewModel = makeViewModel()
        await viewModel.speedTestButtonTapped()

        #expect(viewModel.state.report?.timings.map(\.label).contains("Speed test, newest photos to cloud") == true)
    }

    @Test func resolveWithNoInputShowsAMessage() async {
        let viewModel = makeViewModel()
        await viewModel.resolveButtonTapped()

        #expect(viewModel.state.report == nil)
        #expect(viewModel.state.statusMessage == "Paste a cloud ID or a report from the other device first.")
    }

    @Test func copyReportCopiesTheTextWithTheTestCaseAndTheResolve() async throws {
        var copied: [String] = []
        let viewModel = makeViewModel { copied.append($0) }
        viewModel.testCaseSelected("T3")
        viewModel.state.resolveInput = "album-C"
        await viewModel.resolveButtonTapped()
        viewModel.copyReportButtonTapped()

        let text = try #require(copied.first)
        #expect(text.contains("Test case: T3"))
        #expect(text.contains("Resolved cloud IDs (1):\n  resolve: album-C\n    local: album-L\n    item: not found on this device"))
        #expect(viewModel.state.statusMessage == "Copied the report for T3.")
    }
}
#endif
