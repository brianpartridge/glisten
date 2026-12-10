//
//  MuteWarningViewModel.swift
//  Glisten
//

import Foundation

/// The one shared record of whether the device is muted.
///
/// The app makes one monitor and passes it to every view model that shows the mute warning.
/// `start()` registers with the platform mute detector one time, so no screen can take the
/// callback from another screen.
@MainActor @Observable
public final class DeviceMuteMonitor {
    public private(set) var isMuted = false
    /// Goes up by one at each change of `isMuted`.
    public private(set) var muteChangeCount = 0

    @ObservationIgnored private let onRegisterMuteCallback: ((@escaping (Bool) -> Void) -> Void)?
    @ObservationIgnored private var isStarted = false

    public init(onRegisterMuteCallback: ((@escaping (Bool) -> Void) -> Void)? = nil) {
        self.onRegisterMuteCallback = onRegisterMuteCallback
    }

    /// Registers the mute callback. Only the first call registers, so each later call does
    /// nothing.
    public func start() {
        guard !isStarted else { return }
        isStarted = true
        onRegisterMuteCallback? { [weak self] muted in
            self?.muteStateChanged(muted)
        }
    }

    private func muteStateChanged(_ muted: Bool) {
        guard isMuted != muted else { return }
        isMuted = muted
        muteChangeCount += 1
    }
}

/// The mute button and its popover for one screen.
///
/// Each screen has its own instance, so a popover on one screen does not open on another.
/// All instances read the same `DeviceMuteMonitor`.
@MainActor @Observable
public final class MuteWarningViewModel {
    public struct ViewState: Equatable, Sendable {
        public var isIndicatorVisible = false
        public var isPopoverPresented = false
        public let systemImage = "speaker.slash.fill"
        public let title = "Sound Is Off"
        public let message = """
            This iPhone is in Silent Mode, so the brushing music and sounds will not play. \
            To turn sound on, flip the Ring/Silent switch or press the Action button on the side of the iPhone.
            """
        public let accessibilityLabel = "Sound is off"
        public let accessibilityHint = "Shows how to turn sound on"

        public init() {}
    }

    public var state: ViewState {
        var state = ViewState()
        state.isIndicatorVisible = deviceMuteMonitor.isMuted
        state.isPopoverPresented = deviceMuteMonitor.isMuted
            && popoverMuteChangeCount == deviceMuteMonitor.muteChangeCount
        return state
    }

    private let deviceMuteMonitor: DeviceMuteMonitor
    /// The monitor's change count when the popover opened. A later mute change closes it.
    private var popoverMuteChangeCount: Int?

    public init(deviceMuteMonitor: DeviceMuteMonitor) {
        self.deviceMuteMonitor = deviceMuteMonitor
    }

    public func buttonTapped() {
        popoverMuteChangeCount = deviceMuteMonitor.muteChangeCount
    }

    public func popoverDismissed() {
        popoverMuteChangeCount = nil
    }
}
