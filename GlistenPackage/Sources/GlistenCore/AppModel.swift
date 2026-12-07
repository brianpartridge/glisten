//
//  AppModel.swift
//  Glisten
//

import Dependencies
import Foundation
import SQLiteData

/// The root model of the app. `GlistenApp` makes it one time, only after `bootstrapGlisten`
/// succeeds, so its fetch reads the real database.
///
/// It owns:
/// - The profile count for the onboarding checks. The fetch observes the profiles table, also
///   changes from iCloud sync.
/// - The one `ProfileListViewModel`, made one time.
/// - The app-active work: the automatic backup, `ReminderSync`, and the photo identifier
///   backfill. `task()` runs the listener of `ReminderSync`.
@MainActor @Observable
public final class AppModel {
    /// The root view model. The app makes it with the factory that it gives to `init`.
    public let profileListViewModel: ProfileListViewModel
    /// Reschedules reminders when a reminder changes, also by iCloud sync.
    public let reminderSync: ReminderSync

    private let photoIdentifierBackfill: PhotoIdentifierBackfillRunner?
    private let automaticBackupDirectory: URL
    private let appVersion: String
    private let appBuild: String

    /// The number of profiles. A value arrives after the commit, so a decision right after a
    /// local write must not read it.
    @ObservationIgnored @FetchOne(Profile.count()) private var profileCount = 0
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    @ObservationIgnored @Dependency(\.date.now) private var now
    @ObservationIgnored @Dependency(\.glistenLog) private var log

    /// True when the database has at least one profile. The onboarding checks read it.
    public var hasProfiles: Bool {
        profileCount > 0
    }

    /// - Parameters:
    ///   - makeProfileListViewModel: Makes the root view model. The init calls it one time. The
    ///     app target gives the closures that need UIKit or the system.
    ///   - notificationScheduler: The scheduler for `ReminderSync`.
    ///   - automaticBackupDirectory: The folder of the daily backups. A test gives a temporary
    ///     folder.
    ///   - photoIdentifierBackfill: Fills and refreshes the photo cloud identifiers each time
    ///     the app becomes active (issue #96). Nil runs no backfill.
    public init(
        makeProfileListViewModel: @MainActor () -> ProfileListViewModel,
        notificationScheduler: any NotificationScheduler,
        photoIdentifierBackfill: PhotoIdentifierBackfillRunner? = nil,
        automaticBackupDirectory: URL = AutomaticBackup.defaultDirectory,
        appVersion: String,
        appBuild: String
    ) {
        self.profileListViewModel = makeProfileListViewModel()
        self.photoIdentifierBackfill = photoIdentifierBackfill
        self.automaticBackupDirectory = automaticBackupDirectory
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.reminderSync = ReminderSync(notificationScheduler: notificationScheduler)
    }

    /// The root view runs it with `.task`, and SwiftUI cancels it when the view goes away. It
    /// runs `ReminderSync` until the cancel.
    public func task() async {
        await reminderSync.run()
    }

    // MARK: - App state

    /// Call it each time the app becomes active. It writes the daily backup when one is due.
    /// Then `ReminderSync` asks for notification permission when a synced profile has a
    /// reminder, and reschedules all reminders. Last, the photo identifier backfill waits for
    /// the first fetch of this launch and runs.
    public func appBecameActive() async {
        writeAutomaticBackupIfDue()
        await reminderSync.appBecameActive()
        await photoIdentifierBackfill?.appBecameActive()
    }

    /// Call it when the app goes to the background.
    public func appEnteredBackground() {
        reminderSync.appEnteredBackground()
    }

    /// The daily backup. It is the safety net if the iCloud data is deleted. A failure changes
    /// no data, so it is only logged.
    private func writeAutomaticBackupIfDue() {
        log.withErrorLogging(.backup, "The automatic backup failed.") {
            _ = try AutomaticBackup.writeIfDue(
                of: database,
                in: automaticBackupDirectory,
                now: now,
                appVersion: appVersion,
                appBuild: appBuild
            )
        }
    }
}
