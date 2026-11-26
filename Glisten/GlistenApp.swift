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
    /// Made one time, so `Mute.shared` gets one callback for the whole app.
    @State private var deviceMuteMonitor = DeviceMuteMonitor { callback in
        Mute.shared.notify = callback
        Mute.shared.check()
    }
    #if DEBUG_MENU
    @State private var debugMenuPresenter = DebugMenuPresenter()
    #endif

    init() {
        // Do not create ProfileManager or a view model when the bootstrap fails. They would
        // read and write an empty database in place of the data that is on the device.
        do {
            try bootstrapGlisten()
            let profileManager = ProfileManager()
            profileManager.removeOrphanedImageCaches()
            _profileManager = State(initialValue: profileManager)
            _databaseErrorDescription = State(initialValue: nil)
        } catch {
            _profileManager = State(initialValue: nil)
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
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, let profileManager {
                RealNotificationScheduler.shared.rescheduleAll(profiles: profileManager.profiles, events: profileManager.allEvents())
            }
        }
        .onChange(of: hasCompletedOnboarding) { _, completed in
            if completed {
                navigationStore.shouldShowOnboardingCreate = true
            }
        }
    }

    /// Runs the bootstrap again after a failure. It changes no data when it fails again.
    /// On success it creates `ProfileManager` and does the work that `.onAppear` skipped.
    private func retryBootstrap() {
        do {
            try bootstrapGlisten()
        } catch {
            databaseErrorDescription = String(describing: error)
            return
        }
        let profileManager = ProfileManager()
        profileManager.removeOrphanedImageCaches()
        self.profileManager = profileManager
        appRouter.connect(profileManager: profileManager, navigationStore: navigationStore)
        appDelegate.appRouter = appRouter
        connectDebugMenu(profileManager: profileManager)
        databaseErrorDescription = nil
    }

    private func connectDebugMenu(profileManager: ProfileManager) {
        #if DEBUG_MENU
        debugMenuPresenter.profileManager = profileManager
        debugMenuPresenter.navigationStore = navigationStore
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

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return AppDelegate.orientationLock
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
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

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
