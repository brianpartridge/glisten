//
//  GlistenApp.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import TipKit
import UserNotifications

@main
struct GlistenApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var profileManager = ProfileManager()
    @State private var navigationStore = NavigationStore()
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    init() {
        try? Tips.configure([
            .displayFrequency(.daily),
            .datastoreLocation(.applicationDefault)
        ])
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if hasCompletedOnboarding {
                    ProfileListView(viewModel: ProfileListViewModel(
                        profileManager: profileManager,
                        navigationStore: navigationStore
                    ))
                } else {
                    WelcomeView {
                        hasCompletedOnboarding = true
                    }
                }
            }
            .onAppear {
                appDelegate.navigationStore = navigationStore
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                NotificationScheduler.shared.rescheduleAll(profiles: profileManager.profiles)
            }
        }
        .onChange(of: hasCompletedOnboarding) { _, completed in
            if completed {
                navigationStore.shouldShowOnboardingCreate = true
            }
        }
    }
}

// MARK: - App Delegate for Orientation Control

class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock = UIInterfaceOrientationMask.portrait
    var navigationStore: NavigationStore?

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
        if let profileIdString = userInfo["profileId"] as? String,
           let profileId = UUID(uuidString: profileIdString) {
            Task { @MainActor in
                self.navigationStore?.navigateToProfile(id: profileId)
            }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
