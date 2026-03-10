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
    
    var body: some Scene {
        WindowGroup {
            ProfileListView(viewModel: ProfileListViewModel(profileManager: ProfileManager()))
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
