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
    @State private var profileManager: ProfileManager?
    @State private var navigationStore: NavigationStore
    @State private var appRouter: AppRouter
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var databaseErrorDescription: String?
    /// iCloud sync. It is made before the bootstrap, so the bootstrap can start the engine.
    @State private var syncController: SyncController
    /// Reschedules reminders when a reminder changes, also by iCloud sync.
    @State private var reminderSync: ReminderSync?
    /// Made one time, so `Mute.shared` gets one callback for the whole app.
    @State private var deviceMuteMonitor = DeviceMuteMonitor { callback in
        Mute.shared.notify = callback
        Mute.shared.check()
    }
    /// The one parallax tilt for all ambient backgrounds.
    @State private var parallaxTiltSource = ParallaxTiltSource()
    #if DEBUG_MENU
    @State private var debugMenuPresenter = DebugMenuPresenter()
    #endif

    init() {
        // Do not create ProfileManager or a view model when the bootstrap fails. They would
        // read and write an empty database in place of the data that is on the device.
        let syncController = SyncController(appVersion: Self.appVersion, appBuild: Self.appBuild)
        _syncController = State(initialValue: syncController)
        do {
            try bootstrapGlisten(syncController: syncController)
            let profileManager = ProfileManager()
            _profileManager = State(initialValue: profileManager)
            _reminderSync = State(initialValue: Self.makeReminderSync(profileManager: profileManager))
            _databaseErrorDescription = State(initialValue: nil)
        } catch {
            _profileManager = State(initialValue: nil)
            _reminderSync = State(initialValue: nil)
            _databaseErrorDescription = State(initialValue: String(describing: error))
        }
        _navigationStore = State(initialValue: NavigationStore())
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
                } else if hasCompletedOnboarding, let profileManager {
                    ProfileListView(viewModel: ProfileListViewModel(
                        profileManager: profileManager,
                        navigationStore: navigationStore,
                        makePhotoService: { RealPhotoService() },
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
                    ))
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
                guard let profileManager else { return }
                appRouter.connect(profileManager: profileManager, navigationStore: navigationStore)
                appDelegate.appRouter = appRouter
                connectDebugMenu(profileManager: profileManager)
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
            if newPhase == .active, profileManager != nil {
                // ReminderSync asks for permission when a synced profile has a reminder, then
                // reschedules all reminders.
                if let reminderSync {
                    Task { await reminderSync.appBecameActive() }
                }
                writeAutomaticBackupIfDue()
            } else if newPhase == .background {
                reminderSync?.appEnteredBackground()
            }
        }
        .onChange(of: hasCompletedOnboarding) { _, completed in
            if completed {
                navigationStore.onboardingCompleted(hasProfiles: !(profileManager?.profiles.isEmpty ?? true))
            }
        }
        // The onboarding checks read `ProfileManager.profiles`, not a fetch. The app makes
        // its state before `bootstrapGlisten` opens the database, so a fetch wrapper here
        // would read no database. The manager exists only after a good bootstrap, and it
        // follows each profile change, also from iCloud sync.
        .onChange(of: profileManager?.profiles.isEmpty ?? true, initial: true) { _, isEmpty in
            // Profiles from iCloud sync skip the welcome screen and the create sheet.
            if NavigationStore.shouldCompleteOnboarding(
                hasCompletedOnboarding: hasCompletedOnboarding,
                hasProfiles: !isEmpty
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

    private static func makeReminderSync(profileManager: ProfileManager) -> ReminderSync {
        let reminderSync = ReminderSync(
            profileManager: profileManager,
            notificationScheduler: RealNotificationScheduler.shared
        )
        reminderSync.start()
        return reminderSync
    }

    /// A daily backup into Documents/Automatic Backups. It is the safety net if iCloud data
    /// is deleted. A failure changes no data, so the app only logs it.
    private func writeAutomaticBackupIfDue() {
        GlistenLog.live.withErrorLogging(.backup, "The automatic backup failed.") {
            _ = try AutomaticBackup.writeIfDue(
                in: AutomaticBackup.defaultDirectory,
                now: Date(),
                appVersion: Self.appVersion,
                appBuild: Self.appBuild
            )
        }
    }

    /// Runs the bootstrap again after a failure. It changes no data when it fails again.
    /// On success it creates `ProfileManager` and does the work that `.onAppear` skipped.
    private func retryBootstrap() {
        do {
            try bootstrapGlisten(syncController: syncController)
        } catch {
            databaseErrorDescription = String(describing: error)
            return
        }
        let profileManager = ProfileManager()
        self.profileManager = profileManager
        reminderSync = Self.makeReminderSync(profileManager: profileManager)
        appRouter.connect(profileManager: profileManager, navigationStore: navigationStore)
        appDelegate.appRouter = appRouter
        connectDebugMenu(profileManager: profileManager)
        databaseErrorDescription = nil
    }

    private func connectDebugMenu(profileManager: ProfileManager) {
        #if DEBUG_MENU
        debugMenuPresenter.profileManager = profileManager
        debugMenuPresenter.navigationStore = navigationStore
        debugMenuPresenter.syncController = syncController
        #endif
    }
}

// MARK: - App Delegate for Orientation Control

class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock = UIInterfaceOrientationMask.portrait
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
        return true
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
