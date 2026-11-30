//
//  DebugMenuPresenter.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set. Shows the debug menu from any screen with a
//  two-finger triple tap. The simulator uses a one-finger triple tap, because
//  multi-touch does not work well there.
//

#if DEBUG_MENU
import SwiftUI
import UIKit
import GlistenCore

@MainActor
final class DebugMenuPresenter: NSObject, UIGestureRecognizerDelegate {
    /// Set by `GlistenApp` after the database opens. The menu does not open before that.
    var profileManager: ProfileManager?
    var navigationStore: NavigationStore?
    var syncController: SyncController?

    private weak var window: UIWindow?
    private weak var presentedController: UIViewController?

    /// Adds the gesture to the window one time. The gesture gets the touches of all screens,
    /// sheets included, because they are all in this window.
    func install(in window: UIWindow) {
        guard self.window !== window else { return }
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.numberOfTapsRequired = 3
        #if targetEnvironment(simulator)
        recognizer.numberOfTouchesRequired = 1
        #else
        recognizer.numberOfTouchesRequired = 2
        #endif
        // Let the touches go to the views too, so the gesture does not block the app.
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        window.addGestureRecognizer(recognizer)
        self.window = window
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        present()
    }

    private func present() {
        guard presentedController == nil,
              let profileManager,
              let navigationStore,
              var topController = window?.rootViewController
        else { return }
        while let presented = topController.presentedViewController, !presented.isBeingDismissed {
            topController = presented
        }

        let info = Bundle.main.infoDictionary
        let viewModel = DebugMenuViewModel(
            profileManager: profileManager,
            navigationStore: navigationStore,
            notificationScheduler: RealNotificationScheduler.shared,
            appVersion: info?["CFBundleShortVersionString"] as? String,
            buildNumber: info?["CFBundleVersion"] as? String,
            syncController: syncController,
            // TEMPORARY: issue #96 spike.
            photoCloudIdentifierService: RealPhotoCloudIdentifierService(),
            copyToPasteboard: { UIPasteboard.general.string = $0 },
            dismiss: { [weak self] in
                self?.presentedController?.dismiss(animated: true)
            }
        )
        let controller = UIHostingController(rootView: DebugMenuView(viewModel: viewModel))
        topController.present(controller, animated: true)
        presentedController = controller
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// An empty view that gives its window to the presenter.
struct DebugMenuGestureInstaller: UIViewRepresentable {
    let presenter: DebugMenuPresenter

    func makeUIView(context: Context) -> WindowObservingView {
        let view = WindowObservingView()
        view.isUserInteractionEnabled = false
        view.onMoveToWindow = { [presenter] window in
            presenter.install(in: window)
        }
        return view
    }

    func updateUIView(_ uiView: WindowObservingView, context: Context) {}

    final class WindowObservingView: UIView {
        var onMoveToWindow: ((UIWindow) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { onMoveToWindow?(window) }
        }
    }
}
#endif
