//
//  UnknownStoredValueTests.swift
//  GlistenCoreTests
//
//  Three columns hold the raw value of an enum: profiles.imageRevealStyle, profiles.tintColor,
//  and tokenLedgerEntries.reason. A newer app version can add a case, and iCloud sync brings
//  the new text to this version. These tests show what each reader does with such a value.
//  Issue #118.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

/// A stored text that this app version does not know, in one of the three enum columns.
enum UnknownStoredValue: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case revealStyle
    case tintColor
    case ledgerReason

    static let profileColumns: [Self] = [.revealStyle, .tintColor]

    /// The text that a newer version could store.
    var text: String {
        switch self {
        case .revealStyle: "Sparkle"
        case .tintColor: "Teal"
        case .ledgerReason: "futureReason"
        }
    }

    var testDescription: String { rawValue }

    /// Writes the text into the column of every row, with raw SQL, as iCloud sync does.
    func store(in db: Database) throws {
        switch self {
        case .revealStyle:
            try #sql("UPDATE \(Profile.self) SET \(quote: "imageRevealStyle") = \(bind: text)").execute(db)
        case .tintColor:
            try #sql("UPDATE \(Profile.self) SET \(quote: "tintColor") = \(bind: text)").execute(db)
        case .ledgerReason:
            try #sql("UPDATE \(TokenLedgerEntry.self) SET \(quote: "reason") = \(bind: text)").execute(db)
        }
    }

    /// The stored texts of the column, read with raw SQL, so the read never decodes the enum.
    func storedTexts(in db: Database) throws -> [String] {
        switch self {
        case .revealStyle:
            try #sql("SELECT \(quote: "imageRevealStyle") FROM \(Profile.self)", as: String.self).fetchAll(db)
        case .tintColor:
            try #sql("SELECT \(quote: "tintColor") FROM \(Profile.self)", as: String.self).fetchAll(db)
        case .ledgerReason:
            try #sql("SELECT \(quote: "reason") FROM \(TokenLedgerEntry.self)", as: String.self).fetchAll(db)
        }
    }
}

/// The seed of each test: one profile with one brush and two ledger entries.
let unknownValueProfileID = UUID(-1)
private let eventID = UUID(-2)
private let knownEntryID = UUID(-3)
private let changedEntryID = UUID(-4)

/// Inserts the seed. Only the entry `changedEntryID` gets the unknown ledger reason, so the
/// balance shows that an unknown entry counts.
func seedUnknownValueRows(_ value: UnknownStoredValue, in db: Database) throws {
    try Profile.insert {
        Profile(id: unknownValueProfileID, name: "Emma", birthday: testBirthday, imageRevealStyle: .flip, tintColor: .red)
    }
    .execute(db)
    try BrushingEvent.insert {
        BrushingEvent(id: eventID, profileID: unknownValueProfileID, timestamp: .testDay(0, hour: 8))
    }
    .execute(db)
    try TokenLedgerEntry.insert {
        TokenLedgerEntry(id: knownEntryID, profileID: unknownValueProfileID, amount: 20, reason: .brushSession, timestamp: testNow)
        TokenLedgerEntry(id: changedEntryID, profileID: unknownValueProfileID, amount: 5, reason: .dailyGoalBonus, timestamp: testNow)
    }
    .execute(db)
    if value == .ledgerReason {
        try #sql("""
            UPDATE \(TokenLedgerEntry.self) SET \(quote: "reason") = \(bind: value.text)
            WHERE \(quote: "id") = \(bind: changedEntryID.uuidString)
            """).execute(db)
    } else {
        try value.store(in: db)
    }
}

// MARK: - Readers

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct UnknownStoredValueReaderTests {
    @Dependency(\.defaultDatabase) private var database

    private func seed(_ value: UnknownStoredValue) throws {
        try database.write { db in try seedUnknownValueRows(value, in: db) }
    }

    @Test(arguments: UnknownStoredValue.allCases)
    func aFullRowReadThrows(_ value: UnknownStoredValue) throws {
        try seed(value)

        #expect(throws: (any Error).self) {
            try database.read { db in
                _ = try Profile.all.fetchAll(db)
                _ = try TokenLedgerEntry.all.fetchAll(db)
            }
        }
    }

    @Test(arguments: UnknownStoredValue.allCases)
    func profileActivityRequestThrows(_ value: UnknownStoredValue) throws {
        try seed(value)

        #expect(throws: (any Error).self) {
            try database.read { db in try ProfileActivityRequest(profileID: unknownValueProfileID).fetch(db) }
        }
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func rowsRequestThrows(_ value: UnknownStoredValue) throws {
        try seed(value)

        #expect(throws: (any Error).self) {
            try database.read { db in try ProfileListViewModel.RowsRequest().fetch(db) }
        }
    }

    /// The fetch wrappers keep the error and give their default value: the screen looks empty.
    @Test(arguments: UnknownStoredValue.profileColumns)
    func aFetchAllOfTheProfilesIsEmpty(_ value: UnknownStoredValue) async throws {
        try seed(value)

        @FetchAll(Profile.inListOrder) var profiles: [Profile]
        try? await $profiles.load()

        #expect(profiles.isEmpty)
        #expect($profiles.loadError != nil)
    }

    @Test(arguments: UnknownStoredValue.allCases)
    func theProfileScreenShowsNoProfile(_ value: UnknownStoredValue) async throws {
        try seed(value)

        let viewModel = ProfileDetailViewModel(profileId: unknownValueProfileID, photoService: FakePhotoService())
        try? await viewModel.$activity.load()

        #expect(viewModel.$activity.loadError != nil)
        #expect(viewModel.state.profileName != "Emma")
        #expect(viewModel.state.tokenBalance == 0)
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func reminderSyncSeesNoProfiles(_ value: UnknownStoredValue) async throws {
        try seed(value)
        let scheduler = FakeNotificationScheduler()

        let reminderSync = ReminderSync(notificationScheduler: scheduler)
        await reminderSync.appBecameActive()

        #expect(scheduler.rescheduleAllCallCount == 1)
        #expect(scheduler.rescheduledProfileIds.isEmpty)
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func aRescheduleAfterAWriteReadsNothing(_ value: UnknownStoredValue) throws {
        try seed(value)
        let scheduler = FakeNotificationScheduler()
        let recorder = LogRecorder()

        scheduler.rescheduleAll(readingFrom: database, log: recorder.log)

        #expect(scheduler.rescheduleAllCallCount == 0)
        #expect(recorder.entries.map(\.message) == ["The profile read for reminders failed."])
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func aDeepLinkOpensNothing(_ value: UnknownStoredValue) throws {
        try seed(value)
        let recorder = LogRecorder()
        let navigationStore = NavigationStore()
        let router = AppRouter()
        router.connect(navigationStore: navigationStore)

        withDependencies { $0.glistenLog = recorder.log } operation: {
            router.handle(.profileDetail(identifier: "Emma"))
        }

        #expect(navigationStore.selectedProfileId == nil)
        #expect(recorder.entries.map(\.message) == ["The deep link profile read failed. The link does nothing."])
    }

    @Test(arguments: UnknownStoredValue.allCases)
    func theExportThrows(_ value: UnknownStoredValue) throws {
        try seed(value)

        #expect(throws: (any Error).self) {
            try DataTransfer.exportData(from: database)
        }
    }
}

// MARK: - Writes

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct UnknownStoredValueWriteTests {
    @Dependency(\.defaultDatabase) private var database

    private func seed(_ value: UnknownStoredValue) throws {
        try database.write { db in try seedUnknownValueRows(value, in: db) }
    }

    /// The edit save writes both enum columns from the form. A form can only hold a known
    /// value, so the save replaces the unknown text. Today the form cannot open, because the
    /// profile screen reads no profile.
    @Test(arguments: UnknownStoredValue.profileColumns)
    func theProfileEditSaveReplacesTheUnknownText(_ value: UnknownStoredValue) throws {
        try seed(value)
        let edit = ProfileEdit(
            name: "Emma Rose",
            birthday: testBirthday,
            avatarImageData: nil,
            selectedAlbumIdentifier: nil,
            imageRevealStyle: .flip,
            tintColor: .red,
            brushingReminder: .default
        )

        let saved = try database.write { db in try ProfileWrites.update(id: unknownValueProfileID, with: edit, in: db) }

        #expect(saved?.name == "Emma Rose")
        let replaced = value == .revealStyle ? "Flip" : "Red"
        #expect(try database.read { db in try value.storedTexts(in: db) } == [replaced])
    }

    @Test
    func aStreakKeeperRedemptionThrows() throws {
        try database.write { db in
            try seedUnknownValueRows(.ledgerReason, in: db)
            // Two brushes on each day from 8 days ago to 2 days ago. Yesterday is missed.
            for offset in -8 ... -2 {
                for hour in [8, 20] {
                    try BrushingEvent.insert {
                        BrushingEvent(
                            id: testID(site: 1, day: offset, hour: hour),
                            profileID: unknownValueProfileID,
                            timestamp: .testDay(offset, hour: hour)
                        )
                    }
                    .execute(db)
                }
            }
            // With the unknown 5 tokens, the balance is exactly the cost. So only the read of
            // the unknown reason can make the redemption fail.
            try #sql("""
                UPDATE \(TokenLedgerEntry.self) SET \(quote: "amount") = \(bind: RewardItem.streakKeeper.cost - 5)
                WHERE \(quote: "id") = \(bind: knownEntryID.uuidString)
                """).execute(db)
        }

        let error = #expect(throws: (any Error).self) {
            try redeemStreakKeeper(for: unknownValueProfileID, now: testNow, calendar: testCalendar)
        }
        #expect(!(error is RewardError))
    }

    #if DEBUG_MENU
    @Test(arguments: UnknownStoredValue.profileColumns)
    func theDebugDuplicateFails(_ value: UnknownStoredValue) throws {
        try seed(value)
        let viewModel = DebugMenuViewModel(
            navigationStore: NavigationStore(),
            notificationScheduler: FakeNotificationScheduler(),
            appVersion: "1.0",
            buildNumber: "7",
            dismiss: {}
        )

        viewModel.duplicateProfileButtonTapped(id: unknownValueProfileID)

        #expect(viewModel.state.statusMessage == "The copy of Emma failed.")
        #expect(try database.read { db in try Profile.fetchCount(db) } == 1)
    }
    #endif
}

// MARK: - Backup and import

@MainActor
@Suite(.tags(.io), .dependencies {
    $0.fileSystem = RealFileSystem()
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct UnknownStoredValueBackupTests {
    @Dependency(\.defaultDatabase) private var database

    private func writeBackup(in folder: TemporaryDirectory, named name: String) throws -> URL {
        try DataTransfer.writeBackup(
            of: database,
            to: folder.url.appending(path: "\(name).glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    /// A backup only counts rows, so it is written. The stage reads each row and rejects it.
    @Test(arguments: UnknownStoredValue.allCases)
    func aBackupIsWrittenButTheStageRejectsIt(_ value: UnknownStoredValue) throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try seedUnknownValueRows(value, in: db) }

        let package = try writeBackup(in: folder, named: "Unknown")

        #expect(throws: BackupPackageError.damaged("Some of its data cannot be read by this version of Glisten.")) {
            try DataTransfer.inspectBackup(at: package, workDir: folder.url.appending(path: "Work"))
        }
    }

    /// The restore reads the live rows first, so a good backup cannot be restored over a live
    /// row with an unknown value.
    @Test(arguments: UnknownStoredValue.allCases)
    func aRestoreOverALiveUnknownValueThrows(_ value: UnknownStoredValue) throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try seedUnknownValueRows(.revealStyle, in: db) }
        try database.write { db in
            try #sql("UPDATE \(Profile.self) SET \(quote: "imageRevealStyle") = 'Flip'").execute(db)
        }
        let package = try writeBackup(in: folder, named: "Good")
        try database.write { db in try value.store(in: db) }

        #expect(throws: (any Error).self) {
            try DataTransfer.importBackup(
                at: package,
                into: database,
                workDir: folder.url.appending(path: "Work"),
                safetyBackupDirectory: folder.url.appending(path: "Safety"),
                now: testNow,
                appVersion: "1.0",
                appBuild: "1"
            )
        }
        #expect(try database.read { db in try value.storedTexts(in: db) }.contains(value.text))
    }

    /// The JSON import also reads the live rows first.
    @Test(arguments: UnknownStoredValue.allCases)
    func aJSONImportOverALiveUnknownValueThrows(_ value: UnknownStoredValue) throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try seedUnknownValueRows(.revealStyle, in: db) }
        try database.write { db in
            try #sql("UPDATE \(Profile.self) SET \(quote: "imageRevealStyle") = 'Flip'").execute(db)
        }
        let data = try DataTransfer.exportData(from: database)
        try database.write { db in try value.store(in: db) }

        #expect(throws: (any Error).self) {
            try DataTransfer.importExport(
                data,
                into: database,
                safetyBackupDirectory: folder.url.appending(path: "Safety"),
                now: testNow,
                appVersion: "1.0",
                appBuild: "1"
            )
        }
        #expect(try database.read { db in try value.storedTexts(in: db) }.contains(value.text))
    }
}
