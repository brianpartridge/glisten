//
//  ProfileManager.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Dependencies
import Foundation
import SQLiteData

/// Holds the profiles for the onboarding checks of the app.
///
/// The writes are in `ProfileWrites`, and each screen reads with its own fetch wrapper. Issue #93
/// phase 6 moves the onboarding checks to an app model and removes this type.
@MainActor @Observable
public final class ProfileManager {
    /// The profiles, also the ones from iCloud sync. The fetch observes the profiles table, so
    /// a change arrives after its commit, not in the same run loop as a local write.
    @ObservationIgnored @FetchAll(Profile.inListOrder) public var profiles: [Profile]

    public init() {}
}
