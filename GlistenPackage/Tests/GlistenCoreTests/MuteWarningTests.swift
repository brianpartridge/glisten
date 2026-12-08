//
//  MuteWarningTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Dependencies
import DependenciesTestSupport
@testable import GlistenCore

@MainActor
private final class FakeMuteSwitch {
    private(set) var registrationCount = 0
    private var callback: ((Bool) -> Void)?

    func register(_ callback: @escaping (Bool) -> Void) {
        registrationCount += 1
        self.callback = callback
    }

    func set(muted: Bool) {
        callback?(muted)
    }
}

@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    $0.continuousClock = ImmediateClock()
    try $0.bootstrapDatabase()
})
@MainActor
struct MuteWarningTests {
    private func makeMonitor(_ muteSwitch: FakeMuteSwitch) -> DeviceMuteMonitor {
        DeviceMuteMonitor(onRegisterMuteCallback: { muteSwitch.register($0) })
    }

    private func makeListViewModel(
        monitor: DeviceMuteMonitor,
        profiles: [Profile] = []
    ) -> ProfileListViewModel {
        for profile in profiles {
            insertProfile(profile)
        }
        return ProfileListViewModel(
            navigationStore: NavigationStore(),
            makePhotoService: { FakePhotoService() },
            deviceMuteMonitor: monitor
        )
    }

    private func makeBrushingViewModel(
        from detail: ProfileDetailViewModel,
        profile: Profile
    ) -> BrushingActivityViewModel {
        BrushingActivityViewModel(
            profile: profile,
            photoService: FakePhotoService(),
            dismiss: {},
            deviceMuteMonitor: detail.deviceMuteMonitor,
            brushingDuration: 5
        )
    }

    @Test func monitorStartsUnmutedAndRegistersOnlyOnce() {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        #expect(monitor.isMuted == false)
        #expect(muteSwitch.registrationCount == 0)

        monitor.start()
        monitor.start()

        #expect(muteSwitch.registrationCount == 1)
    }

    @Test func monitorFollowsTheMuteSwitch() {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        monitor.start()

        muteSwitch.set(muted: true)
        #expect(monitor.isMuted == true)

        muteSwitch.set(muted: false)
        #expect(monitor.isMuted == false)
    }

    @Test func warningIsHiddenWhileUnmuted() {
        let monitor = DeviceMuteMonitor()
        let warning = MuteWarningViewModel(deviceMuteMonitor: monitor)
        #expect(warning.state.isIndicatorVisible == false)
        #expect(warning.state.isPopoverPresented == false)
    }

    @Test func warningTextIsInState() {
        let warning = MuteWarningViewModel(deviceMuteMonitor: DeviceMuteMonitor())
        #expect(warning.state.systemImage == "speaker.slash.fill")
        #expect(warning.state.title == "Sound Is Off")
        #expect(warning.state.message.contains("Silent Mode"))
        #expect(warning.state.accessibilityLabel == "Sound is off")
        #expect(warning.state.accessibilityHint == "Shows how to turn sound on")
    }

    @Test func buttonTapPresentsPopoverAndDismissHidesIt() {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        monitor.start()
        muteSwitch.set(muted: true)
        let warning = MuteWarningViewModel(deviceMuteMonitor: monitor)

        warning.buttonTapped()
        #expect(warning.state.isPopoverPresented == true)

        warning.popoverDismissed()
        #expect(warning.state.isPopoverPresented == false)
    }

    @Test func unmuteHidesIndicatorAndPopover() {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        monitor.start()
        muteSwitch.set(muted: true)
        let warning = MuteWarningViewModel(deviceMuteMonitor: monitor)
        warning.buttonTapped()

        muteSwitch.set(muted: false)

        #expect(warning.state.isIndicatorVisible == false)
        #expect(warning.state.isPopoverPresented == false)
    }

    @Test func muteAgainAfterUnmuteDoesNotReopenPopover() {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        monitor.start()
        muteSwitch.set(muted: true)
        let warning = MuteWarningViewModel(deviceMuteMonitor: monitor)
        warning.buttonTapped()

        muteSwitch.set(muted: false)
        muteSwitch.set(muted: true)

        #expect(warning.state.isIndicatorVisible == true)
        #expect(warning.state.isPopoverPresented == false)
    }

    @Test func muteShowsIndicatorOnPagerAndBrushingScreens() async {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        let profile = Profile(id: UUID(-1001), name: "Emma", birthday: testBirthday)
        let list = makeListViewModel(monitor: monitor, profiles: [profile])
        let detail = list.makeProfileDetailViewModel(for: profile.id)
        await detail.task()
        let brushing = makeBrushingViewModel(from: detail, profile: profile)

        #expect(list.muteWarningViewModel.state.isIndicatorVisible == false)
        #expect(brushing.muteWarningViewModel.state.isIndicatorVisible == false)

        muteSwitch.set(muted: true)
        #expect(list.muteWarningViewModel.state.isIndicatorVisible == true)
        #expect(detail.muteWarningViewModel.state.isIndicatorVisible == true)
        #expect(brushing.muteWarningViewModel.state.isIndicatorVisible == true)

        muteSwitch.set(muted: false)
        #expect(list.muteWarningViewModel.state.isIndicatorVisible == false)
        #expect(detail.muteWarningViewModel.state.isIndicatorVisible == false)
        #expect(brushing.muteWarningViewModel.state.isIndicatorVisible == false)
    }

    @Test func allScreensReadOneMonitor() {
        let monitor = DeviceMuteMonitor()
        let profile = Profile(id: UUID(-1002), name: "Emma", birthday: testBirthday)
        let list = makeListViewModel(monitor: monitor, profiles: [profile])
        let detail = list.makeProfileDetailViewModel(for: profile.id)
        let brushing = makeBrushingViewModel(from: detail, profile: profile)

        #expect(detail.deviceMuteMonitor === monitor)
        #expect(brushing.deviceMuteMonitor === monitor)
    }

    @Test func secondProfilePageDoesNotStealTheCallback() async {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        let first = Profile(id: UUID(-1003), name: "Emma", birthday: testBirthday)
        let second = Profile(id: UUID(-1004), name: "Liam", birthday: testBirthday)
        let list = makeListViewModel(monitor: monitor, profiles: [first, second])
        let firstPage = list.makeProfileDetailViewModel(for: first.id)
        let secondPage = list.makeProfileDetailViewModel(for: second.id)

        await firstPage.task()
        await secondPage.task()
        await firstPage.task()
        muteSwitch.set(muted: true)

        #expect(muteSwitch.registrationCount == 1)
        #expect(firstPage.muteWarningViewModel.state.isIndicatorVisible == true)
        #expect(secondPage.muteWarningViewModel.state.isIndicatorVisible == true)
        #expect(list.muteWarningViewModel.state.isIndicatorVisible == true)
    }

    @Test func eachScreenHasItsOwnPopover() async {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        let profile = Profile(id: UUID(-1005), name: "Emma", birthday: testBirthday)
        let list = makeListViewModel(monitor: monitor, profiles: [profile])
        let detail = list.makeProfileDetailViewModel(for: profile.id)
        await detail.task()
        let brushing = makeBrushingViewModel(from: detail, profile: profile)
        muteSwitch.set(muted: true)

        brushing.muteWarningViewModel.buttonTapped()

        #expect(brushing.muteWarningViewModel.state.isPopoverPresented == true)
        #expect(list.muteWarningViewModel.state.isPopoverPresented == false)
    }

    @Test func muteDoesNotAddAStatusMessage() async {
        let muteSwitch = FakeMuteSwitch()
        let monitor = makeMonitor(muteSwitch)
        let profile = Profile(id: UUID(-1006), name: "Emma", birthday: testNow)
        let list = makeListViewModel(monitor: monitor, profiles: [profile])
        let detail = list.makeProfileDetailViewModel(for: profile.id)
        await detail.task()

        muteSwitch.set(muted: true)

        #expect(detail.state.statusMessages.map(\.id) == ["birthday"])
        #expect(detail.state.statusMessages.first?.text == "Happy Birthday, Emma!")
    }
}
