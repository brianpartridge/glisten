//
//  ProfileDetailBrushingNavigationTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Dependencies
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileDetailBrushingNavigationTests {

    private func makeDetailViewModel(
        imageRevealStyle: ImageRevealStyle = .flip,
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler(),
        deviceMuteMonitor: DeviceMuteMonitor = DeviceMuteMonitor(),
        brushingActivityServices: BrushingActivityServices = BrushingActivityServices()
    ) -> ProfileDetailViewModel {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday, imageRevealStyle: imageRevealStyle)
        manager.addProfile(profile)
        let model = ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: FakePhotoService(),
            deviceMuteMonitor: deviceMuteMonitor,
            notificationScheduler: notificationScheduler,
            brushingActivityServices: brushingActivityServices
        )
        return model
    }

    private func editRevealStyle(_ model: ProfileDetailViewModel, to style: ImageRevealStyle) async {
        model.editButtonTapped()
        guard let editVM = model.editProfileViewModel else {
            Issue.record("Expected an edit view model")
            return
        }
        editVM.state.imageRevealStyle = style
        await editVM.saveButtonTapped()
    }

    private func endBrush(_ model: ProfileDetailViewModel) {
        model.state.navigateToBrushingActivity = false
        if let child = model.brushingActivityViewModel {
            model.brushingActivityDisappeared(child)
        }
    }

    @Test func noBrushingViewModelBeforeStart() {
        let model = makeDetailViewModel()
        #expect(model.brushingActivityViewModel == nil)
        #expect(model.state.navigateToBrushingActivity == false)
    }

    @Test func startBrushingCreatesViewModelAndNavigates() {
        let model = makeDetailViewModel(imageRevealStyle: .flip)
        model.startBrushingButtonTapped()
        #expect(model.state.navigateToBrushingActivity)
        #expect(model.brushingActivityViewModel?.state.imageRevealStyle == .flip)
    }

    @Test func brushAfterRevealStyleEditUsesNewStyle() async {
        let model = makeDetailViewModel(imageRevealStyle: .flip)
        await editRevealStyle(model, to: .bubbles)
        #expect(model.currentProfile()?.imageRevealStyle == .bubbles)

        model.startBrushingButtonTapped()

        #expect(model.brushingActivityViewModel?.state.imageRevealStyle == .bubbles)
    }

    @Test func brushAfterEditBetweenTwoBrushesUsesNewStyle() async {
        let model = makeDetailViewModel(imageRevealStyle: .flip)
        model.startBrushingButtonTapped()
        endBrush(model)
        await editRevealStyle(model, to: .slideUp)

        model.startBrushingButtonTapped()

        #expect(model.brushingActivityViewModel?.state.imageRevealStyle == .slideUp)
    }

    @Test func twoBrushesGiveTwoDistinctViewModels() {
        let model = makeDetailViewModel()
        model.startBrushingButtonTapped()
        let first = model.brushingActivityViewModel
        endBrush(model)
        model.startBrushingButtonTapped()
        let second = model.brushingActivityViewModel
        #expect(first != nil)
        #expect(second != nil)
        #expect(first !== second)
    }

    @Test func cancelledBrushLeavesNoViewModel() {
        let model = makeDetailViewModel()
        model.startBrushingButtonTapped()
        let child = model.brushingActivityViewModel
        model.state.navigateToBrushingActivity = false
        if let child {
            model.brushingActivityDisappeared(child)
        }
        #expect(child != nil)
        #expect(model.brushingActivityViewModel == nil)
    }

    @Test func oldScreenDisappearingKeepsNewViewModel() throws {
        let model = makeDetailViewModel()
        model.startBrushingButtonTapped()
        let first = try #require(model.brushingActivityViewModel)
        model.state.navigateToBrushingActivity = false
        model.startBrushingButtonTapped()
        let second = try #require(model.brushingActivityViewModel)
        model.brushingActivityDisappeared(first)
        #expect(model.brushingActivityViewModel === second)
    }

    @Test func injectedSchedulerReachesBrushingViewModel() throws {
        let scheduler = FakeNotificationScheduler()
        let model = makeDetailViewModel(notificationScheduler: scheduler)
        model.startBrushingButtonTapped()
        let child = try #require(model.brushingActivityViewModel)
        #expect((child.notificationScheduler as? FakeNotificationScheduler) === scheduler)
    }

    @Test func brushingViewModelSharesTheParentMuteMonitor() throws {
        var muteCallback: ((Bool) -> Void)?
        let monitor = DeviceMuteMonitor(onRegisterMuteCallback: { muteCallback = $0 })
        let model = makeDetailViewModel(deviceMuteMonitor: monitor)
        model.startBrushingButtonTapped()
        let child = try #require(model.brushingActivityViewModel)
        #expect(child.deviceMuteMonitor === monitor)
        #expect(child.muteWarningViewModel.state.isIndicatorVisible == false)

        monitor.start()
        muteCallback?(true)

        #expect(child.muteWarningViewModel.state.isIndicatorVisible)
    }

    @Test func soundManagerIsCreatedOncePerBrush() {
        var soundManagerCount = 0
        let services = BrushingActivityServices(makeSoundManager: {
            soundManagerCount += 1
            return FakeSoundManager()
        })
        let model = makeDetailViewModel(brushingActivityServices: services)
        #expect(soundManagerCount == 0)
        model.startBrushingButtonTapped()
        #expect(soundManagerCount == 1)
        endBrush(model)
        model.startBrushingButtonTapped()
        #expect(soundManagerCount == 2)
    }

    @Test func brushingDurationIsReadAtTheStartOfEachBrush() throws {
        var duration: TimeInterval? = 10
        let services = BrushingActivityServices(brushingDuration: { duration })
        let model = makeDetailViewModel(brushingActivityServices: services)
        duration = 30

        model.startBrushingButtonTapped()
        let first = try #require(model.brushingActivityViewModel)
        #expect(first.brushingDuration == 30)
        endBrush(model)
        duration = 5

        model.startBrushingButtonTapped()
        let second = try #require(model.brushingActivityViewModel)
        #expect(second.brushingDuration == 5)
        #expect(first.brushingDuration == 30)
        endBrush(model)
        duration = nil

        model.startBrushingButtonTapped()
        let third = try #require(model.brushingActivityViewModel)
        #expect(third.brushingDuration == BrushingActivityViewModel.defaultBrushingDuration)
    }

    @Test func brushingControlStyleIsReadAtTheStartOfEachBrush() throws {
        var style = BrushingControlStyle.legacy
        let services = BrushingActivityServices(brushingControlStyle: { style })
        let model = makeDetailViewModel(brushingActivityServices: services)
        style = .floating

        model.startBrushingButtonTapped()
        let first = try #require(model.brushingActivityViewModel)
        #expect(first.state.controlStyle == .floating)
        endBrush(model)
        style = .legacy

        model.startBrushingButtonTapped()
        let second = try #require(model.brushingActivityViewModel)
        #expect(second.state.controlStyle == .legacy)
        #expect(first.state.controlStyle == .floating)
    }

    @Test func listViewModelPassesServicesToDetailViewModel() {
        var soundManagerCount = 0
        let services = BrushingActivityServices(makeSoundManager: {
            soundManagerCount += 1
            return FakeSoundManager()
        })
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday)
        manager.addProfile(profile)
        let listVM = ProfileListViewModel(
            profileManager: manager,
            navigationStore: NavigationStore(),
            makePhotoService: { FakePhotoService() },
            brushingActivityServices: services
        )
        let detailVM = listVM.makeProfileDetailViewModel(for: profile.id)
        detailVM.startBrushingButtonTapped()
        #expect(soundManagerCount == 1)
    }
}
