//
//  GlistenApp.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

@main
struct GlistenApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var profileManager = ProfileManager()

    var body: some Scene {
        WindowGroup {
            ProfileListView(viewModel: ProfileListViewModel(profileManager: profileManager))
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                NotificationScheduler.shared.rescheduleAll(profiles: profileManager.profiles)
            }
        }
    }
}

// MARK: - App Delegate for Orientation Control

class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock = UIInterfaceOrientationMask.portrait
    
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return AppDelegate.orientationLock
    }
}
