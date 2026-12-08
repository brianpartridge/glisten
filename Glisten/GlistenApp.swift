//
//  GlistenApp.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import TipKit
import UserNotifications
import GlistenCore

@main
struct GlistenApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    /// `nil` when the database could not be opened. Then `databaseErrorDescription` is set.
    @State private var appModel: AppModel?
    @State private var navigationStore: NavigationStore
    @State private var appRouter: AppRouter
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var databaseErrorDescription: String?
    /// iCloud sync. It is made before the bootstrap, so the bootstrap can start the engine.
    @State private var syncController: SyncController
    /// Made one time, so `Mute.shared` gets one callback for the whole app.
    @State private var deviceMuteMonitor: DeviceMuteMonitor
    /// The one parallax tilt for all ambient backgrounds.
    @State private var parallaxTiltSource = ParallaxTiltSource()
    #if DEBUG_MENU
    @State private var debugMenuPresenter = DebugMenuPresenter()
    #endif

    init() {
        // Do not create the app model or a view model when the bootstrap fails. They would
        // read and write an empty database in place of the data that is on the device.
        let syncController = SyncController(appVersion: Self.appVersion, appBuild: Self.appBuild)
        _syncController = State(initialValue: syncController)
        let navigationStore = NavigationStore()
        _navigationStore = State(initialValue: navigationStore)
        let deviceMuteMonitor = DeviceMuteMonitor { callback in
            Mute.shared.notify = callback
            Mute.shared.check()
        }
        _deviceMuteMonitor = State(initialValue: deviceMuteMonitor)
        do {
            try bootstrapGlisten(syncController: syncController)
            _appModel = State(initialValue: Self.makeAppModel(
                navigationStore: navigationStore,
                deviceMuteMonitor: deviceMuteMonitor,
                syncController: syncController
            ))
            _databaseErrorDescription = State(initialValue: nil)
        } catch {
            _appModel = State(initialValue: nil)
            _databaseErrorDescription = State(initialValue: String(describing: error))
        }
        _appRouter = State(initialValue: AppRouter())
        try? Tips.configure([
            .displayFrequency(.daily),
            .datastoreLocation(.applicationDefault)
        ])
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let databaseErrorDescription {
                    DatabaseErrorView(errorDescription: databaseErrorDescription, onTryAgain: retryBootstrap)
                } else if hasCompletedOnboarding, let appModel {
                    ProfileListView(viewModel: appModel.profileListViewModel)
                } else {
                    WelcomeView {
                        hasCompletedOnboarding = true
                    }
                }
            }
            .background(ParallaxMotionReader(source: parallaxTiltSource))
            .environment(\.parallaxTiltSource, parallaxTiltSource)
            #if DEBUG_MENU
            .background(DebugMenuGestureInstaller(presenter: debugMenuPresenter))
            #endif
            .onAppear {
                guard let appModel else { return }
                appRouter.connect(navigationStore: navigationStore)
                appDelegate.appRouter = appRouter
                connectDebugMenu(appModel: appModel)
            }
            // Keyed by the app model, so a model that `retryBootstrap` makes starts its own task.
            .task(id: appModel.map(ObjectIdentifier.init)) {
                await appModel?.task()
            }
            .onOpenURL { url in
                appRouter.handleIncomingURL(url)
            }
            .alert(
                syncController.accountChangePrompt?.title ?? "",
                isPresented: $syncController.isAccountChangeAlertPresented,
                presenting: syncController.accountChangePrompt
            ) { prompt in
                if prompt.canRemoveLocalData {
                    Button(prompt.removeButtonTitle, role: .destructive) {
                        syncController.removeLocalDataButtonTapped()
                    }
                }
                Button(prompt.keepButtonTitle, role: .cancel) {
                    syncController.keepLocalDataButtonTapped()
                }
            } message: { prompt in
                Text(prompt.message)
            }
            .sheet(
                isPresented: $syncController.isAccountChangeParentalGatePresented,
                onDismiss: { Task { await syncController.accountChangeParentalGateDismissed() } },
                content: { ParentalGateView { syncController.accountChangeParentalGatePassed() } }
            )
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, let appModel {
                // The daily backup, then ReminderSync asks for permission when a synced profile
                // has a reminder, and reschedules all reminders.
                Task { await appModel.appBecameActive() }
            } else if newPhase == .background {
                appModel?.appEnteredBackground()
            }
        }
        .onChange(of: hasCompletedOnboarding) { _, completed in
            if completed {
                navigationStore.onboardingCompleted(hasProfiles: appModel?.hasProfiles ?? false)
            }
        }
        // The onboarding checks read `AppModel.hasProfiles`. The app makes its state before
        // `bootstrapGlisten` opens the database, so a fetch wrapper here would read no
        // database. The app model exists only after a good bootstrap, and its fetch follows each
        // profile change, also from iCloud sync.
        .onChange(of: appModel?.hasProfiles ?? false, initial: true) { _, hasProfiles in
            // Profiles from iCloud sync skip the welcome screen and the create sheet.
            if NavigationStore.shouldCompleteOnboarding(
                hasCompletedOnboarding: hasCompletedOnboarding,
                hasProfiles: hasProfiles
            ) {
                hasCompletedOnboarding = true
            }
        }
    }

    private static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    private static var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }

    /// Makes the app model and its one `ProfileListViewModel`, with the real services. Call it
    /// only after a good bootstrap.
    /// The screens share one device-only cache of resolved local identifiers (issue #96). The
    /// backfill clears it each time the app becomes active.
    private static func makeAppModel(
        navigationStore: NavigationStore,
        deviceMuteMonitor: DeviceMuteMonitor,
        syncController: SyncController
    ) -> AppModel {
        let photoIdentifierCache = PhotoIdentifierCache()
        return AppModel(
            makeProfileListViewModel: {
                ProfileListViewModel(
                    navigationStore: navigationStore,
                    makePhotoService: { CachingPhotoService(base: RealPhotoService(), cache: photoIdentifierCache) },
                    albumTitleProvider: { RealPhotoService().getAlbumTitle(for: $0) },
                    onUpdateTipParameters: { count, hasReminders in
                        StartBrushingTip.brushingEventCount = count
                        AddMorePhotosTip.brushingEventCount = count
                        SetUpRemindersTip.brushingEventCount = count
                        SetUpRemindersTip.hasRemindersEnabled = hasReminders
                    },
                    deviceMuteMonitor: deviceMuteMonitor,
                    notificationScheduler: RealNotificationScheduler.shared,
                    brushingActivityServices: .live
                )
            },
            notificationScheduler: RealNotificationScheduler.shared,
            photoIdentifierBackfill: PhotoIdentifierBackfillRunner(
                photoService: RealPhotoService(),
                cache: photoIdentifierCache,
                waitForFirstFetch: {
                    await syncController.waitForFirstFetchEnd(timeout: SyncController.firstFetchTimeLimit)
                }
            ),
            appVersion: appVersion,
            appBuild: appBuild
        )
    }

    /// Runs the bootstrap again after a failure. It changes no data when it fails again.
    /// On success it creates the app model and does the work that `.onAppear` skipped.
    private func retryBootstrap() {
        do {
            try bootstrapGlisten(syncController: syncController)
        } catch {
            databaseErrorDescription = String(describing: error)
            return
        }
        let appModel = Self.makeAppModel(
            navigationStore: navigationStore,
            deviceMuteMonitor: deviceMuteMonitor,
            syncController: syncController
        )
        self.appModel = appModel
        appRouter.connect(navigationStore: navigationStore)
        appDelegate.appRouter = appRouter
        connectDebugMenu(appModel: appModel)
        databaseErrorDescription = nil
    }

    private func connectDebugMenu(appModel: AppModel) {
        #if DEBUG_MENU
        debugMenuPresenter.appModel = appModel
        debugMenuPresenter.navigationStore = navigationStore
        debugMenuPresenter.syncController = syncController
        debugMenuPresenter.pushDiagnostics = appDelegate.pushDiagnostics
        #endif
    }
}

// MARK: - App Delegate for Orientation Control

class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock = UIInterfaceOrientationMask.portrait
    /// The push registration and the received remote notifications. The debug menu shows it.
    let pushDiagnostics = PushDiagnostics()
    private var pendingNotificationUserInfo: [AnyHashable: Any]?
    var appRouter: AppRouter? {
        didSet {
            guard let appRouter, let pendingNotificationUserInfo else { return }
            appRouter.handleNotificationUserInfo(pendingNotificationUserInfo)
            self.pendingNotificationUserInfo = nil
        }
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Silent pushes from CloudKit need the registration. It shows no prompt.
        application.registerForRemoteNotifications()
        return true
    }

    // MARK: - Remote notifications

    /// The token is never stored or logged. `CKSyncEngine` gets its pushes from the system and
    /// does not need it.
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        pushDiagnostics.registrationSucceeded()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        pushDiagnostics.registrationFailed(error)
    }

    /// Only logs the push. `CKSyncEngine` gets the same push from the system and schedules its
    /// own fetch, so the app does not fetch here. The handler is called at once with `.noData`,
    /// because this method fetches nothing.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        let state: PushDiagnostics.ApplicationState = switch application.applicationState {
        case .active: .active
        case .inactive: .inactive
        case .background: .background
        @unknown default: .background
        }
        pushDiagnostics.remoteNotificationReceived(
            RemoteNotificationSummary(userInfo: userInfo),
            applicationState: state
        )
        completionHandler(.noData)
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return AppDelegate.orientationLock
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        Task { @MainActor in
            if let appRouter = self.appRouter {
                appRouter.handleNotificationUserInfo(userInfo)
            } else {
                self.pendingNotificationUserInfo = userInfo
            }
        }
        completionHandler()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
