//
//  UnknownStoredValueTests.swift
//  GlistenCoreTests
//
//  Three columns hold the raw value of an enum: profiles.imageRevealStyle, profiles.tintColor,
//  and tokenLedgerEntries.reason. A newer app version can add a case, and iCloud sync brings
//  the new text to this version. Each reader keeps the row and the text, and the app shows a
//  fallback. Issue #118.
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

    /// The profile of the seed, with the unknown value where this case stores it.
    var expectedProfile: Profile {
        Profile(
            id: unknownValueProfileID,
            name: "Emma",
            birthday: testBirthday,
            imageRevealStyle: self == .revealStyle ? ImageRevealStyle(rawValue: text) : .flip,
            tintColor: self == .tintColor ? ProfileColor(rawValue: text) : .red
        )
    }

    /// The reason of the entry `changedEntryID` after the seed.
    var expectedChangedReason: TokenLedgerReason {
        self == .ledgerReason ? TokenLedgerReason(rawValue: text) : .dailyGoalBonus
    }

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

/// The seed of each test: one profile with one brush and two ledger entries, 20 and 5 tokens.
let unknownValueProfileID = UUID(-1)
private let eventID = UUID(-2)
private let knownEntryID = UUID(-3)
let changedEntryID = UUID(-4)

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
            WHERE \(quote: "id") = \(bind: changedEntryID.uuidString.lowercased())
            """).execute(db)
    } else {
        try value.store(in: db)
    }
}

// MARK: - Type

struct StoredEnumTests {
    @Test
    func eachKnownTextGivesItsCase() {
        for style in ImageRevealStyle.allCases {
            #expect(ImageRevealStyle(rawValue: style.rawValue) == style)
            #expect(ImageRevealStyle(knownRawValue: style.rawValue) == style)
            #expect(style.isKnown)
        }
        for color in ProfileColor.allCases {
            #expect(ProfileColor(rawValue: color.rawValue) == color)
            #expect(ProfileColor(knownRawValue: color.rawValue) == color)
            #expect(color.isKnown)
        }
        for reason in TokenLedgerReason.allCases {
            #expect(TokenLedgerReason(rawValue: reason.rawValue) == reason)
            #expect(TokenLedgerReason(knownRawValue: reason.rawValue) == reason)
            #expect(reason.isKnown)
        }
    }

    /// The stored texts must never change. Older versions and the export files use them.
    @Test
    func theKnownTextsDoNotChange() {
        #expect(ProfileColor.allCases.map(\.rawValue) == [
            "Blue", "Purple", "Pink", "Red", "Orange", "Yellow", "Green", "Indigo", "Mint", "Cyan"
        ])
        #expect(TokenLedgerReason.allCases.map(\.rawValue) == [
            "brushSession", "dailyGoalBonus", "streakBonus", "streakKeeperRedemption"
        ])
    }

    @Test
    func anUnknownTextKeepsItsText() {
        let style = ImageRevealStyle(rawValue: "Sparkle")
        let color = ProfileColor(rawValue: "Teal")
        let reason = TokenLedgerReason(rawValue: "futureReason")
        let empty = TokenLedgerReason(rawValue: "")

        #expect(style == .unknown("Sparkle"))
        #expect(color == .unknown("Teal"))
        #expect(reason == .unknown("futureReason"))
        #expect(empty == .unknown(""))
        #expect(style.rawValue == "Sparkle")
        #expect(color.rawValue == "Teal")
        #expect(reason.rawValue == "futureReason")
        #expect(!style.isKnown && !color.isKnown && !reason.isKnown)
        let knownStyle = ImageRevealStyle(knownRawValue: "Sparkle")
        let knownColor = ProfileColor(knownRawValue: "Teal")
        let knownReason = TokenLedgerReason(knownRawValue: "futureReason")
        #expect(knownStyle == nil)
        #expect(knownColor == nil)
        #expect(knownReason == nil)
    }

    @Test
    func allCasesHasOnlyTheKnownCases() {
        #expect(ImageRevealStyle.allCases.count == 10)
        #expect(ProfileColor.allCases.count == 10)
        #expect(TokenLedgerReason.allCases.count == 4)
        #expect(ImageRevealStyle.allCases.allSatisfy { $0.isKnown })
        #expect(ProfileColor.allCases.allSatisfy { $0.isKnown })
        #expect(TokenLedgerReason.allCases.allSatisfy { $0.isKnown })
    }

    /// The match is exact, so a text in another letter case is unknown.
    @Test
    func theMatchIsExact() {
        let lowercase = ImageRevealStyle(rawValue: "fade")
        #expect(!lowercase.isKnown)
        #expect(lowercase != .fade)
        #expect(ImageRevealStyle(rawValue: "Fade").isKnown)
    }

    /// Equality and the hash compare the stored texts, also through a generic function.
    @Test
    func equalityComparesTheStoredText() {
        func isEqual<T: Equatable>(_ lhs: T, _ rhs: T) -> Bool { lhs == rhs }
        let handMade = ImageRevealStyle.unknown("Fade")

        #expect(handMade == .fade)
        #expect(isEqual(handMade, ImageRevealStyle.fade))
        #expect(Set([handMade, .fade]).count == 1)
        #expect(isEqual(ProfileColor.unknown("Teal"), ProfileColor(rawValue: "Teal")))
        #expect(!isEqual(ProfileColor.unknown("Teal"), ProfileColor.blue))
    }

    @Test
    func theDisplayUsesTheFallback() {
        let style = ImageRevealStyle(rawValue: "Sparkle")
        let color = ProfileColor(rawValue: "Teal")

        #expect(style.resolved == .bubbles)
        #expect(ImageRevealStyle.flip.resolved == .flip)
        #expect(color.resolved == .blue)
        #expect(ProfileColor.red.resolved == .red)
        #expect(color.color == ProfileColor.blue.color)
        #expect(color.displayColor == ProfileColor.blue.displayColor)
        #expect(color.emoji == ProfileColor.blue.emoji)
        #expect(color.id == "Teal")
    }

    @Test
    func codableKeepsTheText() throws {
        struct Values: Codable, Equatable {
            var style: ImageRevealStyle
            var color: ProfileColor
            var reason: TokenLedgerReason
        }
        let values = Values(
            style: ImageRevealStyle(rawValue: "Sparkle"),
            color: ProfileColor(rawValue: "Teal"),
            reason: TokenLedgerReason(rawValue: "futureReason")
        )
        let known = Values(style: .slideUp, color: .mint, reason: .streakBonus)

        let data = try JSONEncoder().encode([values, known])
        let json = try #require(String(data: data, encoding: .utf8))

        #expect(try JSONDecoder().decode([Values].self, from: data) == [values, known])
        #expect(json.contains(#""style":"Sparkle""#))
        #expect(json.contains(#""style":"Slide Up""#))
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
    func aFullRowReadKeepsTheText(_ value: UnknownStoredValue) throws {
        try seed(value)

        let (profiles, entries) = try database.read { db in
            (try Profile.all.fetchAll(db), try TokenLedgerEntry.order(by: \.amount).fetchAll(db))
        }

        #expect(profiles == [value.expectedProfile])
        #expect(entries.map(\.reason) == [value.expectedChangedReason, .brushSession])
    }

    /// The profile screen, the history, and the Rewards Shop read this request. An entry with
    /// an unknown reason counts in the balance.
    @Test(arguments: UnknownStoredValue.allCases)
    func profileActivityRequestReadsTheRow(_ value: UnknownStoredValue) throws {
        try seed(value)

        let activity = try database.read { db in
            try ProfileActivityRequest(profileID: unknownValueProfileID).fetch(db)
        }

        #expect(activity.profile == value.expectedProfile)
        #expect(activity.events.count == 1)
        #expect(activity.tokenBalance == 25)
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func rowsRequestReadsTheRow(_ value: UnknownStoredValue) throws {
        try seed(value)

        let rows = try database.read { db in try ProfileListViewModel.RowsRequest().fetch(db) }

        #expect(rows.profiles == [value.expectedProfile])
        #expect(rows.events.count == 1)
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func aFetchAllOfTheProfilesReadsTheRow(_ value: UnknownStoredValue) async throws {
        try seed(value)

        @FetchAll(Profile.inListOrder) var profiles: [Profile]
        try await $profiles.load()

        #expect(profiles == [value.expectedProfile])
        #expect($profiles.loadError == nil)
    }

    @Test(arguments: UnknownStoredValue.allCases)
    func theProfileScreenShowsTheProfile(_ value: UnknownStoredValue) async throws {
        try seed(value)

        let viewModel = ProfileDetailViewModel(profileId: unknownValueProfileID, photoService: FakePhotoService())
        try await viewModel.$activity.load()

        #expect(viewModel.$activity.loadError == nil)
        #expect(viewModel.state.profileName == "Emma")
        #expect(viewModel.state.tokenBalance == 25)
        #expect(ProfileColor(rawValue: viewModel.state.profileTintColorRawValue).color == value.expectedProfile.tintColor.color)
    }

    /// A value that arrives while the screen is open, as from iCloud sync, updates the screen.
    @Test(arguments: UnknownStoredValue.allCases)
    func aLiveChangeToAnUnknownValueUpdatesTheScreen(_ value: UnknownStoredValue) async throws {
        try await database.write { db in
            try seedUnknownValueRows(.revealStyle, in: db)
            try #sql("UPDATE \(Profile.self) SET \(quote: "imageRevealStyle") = 'Flip'").execute(db)
        }
        let viewModel = ProfileDetailViewModel(profileId: unknownValueProfileID, photoService: FakePhotoService())
        #expect(viewModel.state.tokenBalance == 25)

        try await database.write { db in
            try value.store(in: db)
            try #sql("UPDATE \(Profile.self) SET \(quote: "name") = 'Emma Rose'").execute(db)
        }

        try await waitUntil { viewModel.state.profileName == "Emma Rose" }
        #expect(viewModel.$activity.loadError == nil)
        #expect(viewModel.state.tokenBalance == 25)
    }

    @Test
    func theProfileScreenShowsTheFallbackColor() async throws {
        try seed(.tintColor)

        let viewModel = ProfileDetailViewModel(profileId: unknownValueProfileID, photoService: FakePhotoService())
        try await viewModel.$activity.load()

        #expect(viewModel.state.profileTintColorRawValue == "Teal")
        #expect(ProfileColor(rawValue: viewModel.state.profileTintColorRawValue).color == ProfileColor.blue.color)
    }

    /// The brushing screen gets the stored style. Its reveal uses `resolved`, so it plays Bubbles.
    @Test
    func theBrushingScreenGetsTheStoredStyle() async throws {
        try seed(.revealStyle)
        let detail = ProfileDetailViewModel(profileId: unknownValueProfileID, photoService: FakePhotoService())
        try await detail.$activity.load()

        detail.startBrushingButtonTapped()

        let brushing = try #require(detail.brushingActivityViewModel)
        #expect(brushing.state.imageRevealStyle == .unknown("Sparkle"))
        #expect(brushing.state.imageRevealStyle.resolved == .bubbles)
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func reminderSyncSeesTheProfile(_ value: UnknownStoredValue) async throws {
        try seed(value)
        let scheduler = FakeNotificationScheduler()

        let reminderSync = ReminderSync(notificationScheduler: scheduler)
        await reminderSync.appBecameActive()

        #expect(scheduler.rescheduleAllCallCount == 1)
        #expect(scheduler.rescheduledProfileIds == [unknownValueProfileID])
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func aRescheduleAfterAWriteReadsTheProfile(_ value: UnknownStoredValue) throws {
        try seed(value)
        let scheduler = FakeNotificationScheduler()
        let recorder = LogRecorder()

        scheduler.rescheduleAll(readingFrom: database, log: recorder.log)

        #expect(scheduler.rescheduledProfileIds == [unknownValueProfileID])
        #expect(recorder.entries.isEmpty)
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func aDeepLinkOpensTheProfile(_ value: UnknownStoredValue) throws {
        try seed(value)
        let recorder = LogRecorder()
        let navigationStore = NavigationStore()
        let router = AppRouter()
        router.connect(navigationStore: navigationStore)

        withDependencies { $0.glistenLog = recorder.log } operation: {
            router.handle(.profileDetail(identifier: "Emma"))
        }

        #expect(navigationStore.selectedProfileId == unknownValueProfileID)
        #expect(recorder.entries.isEmpty)
    }

    @Test(arguments: UnknownStoredValue.allCases)
    func theExportKeepsTheText(_ value: UnknownStoredValue) throws {
        try seed(value)

        let file = try ExportV2.decoder().decode(ExportV2.File.self, from: DataTransfer.exportData(from: database))

        let profile = try #require(file.profiles.first)
        #expect(profile.imageRevealStyle == value.expectedProfile.imageRevealStyle.rawValue)
        #expect(profile.tintColor == value.expectedProfile.tintColor.rawValue)
        #expect(Set(profile.tokenLedgerEntries.map(\.reason)) == ["brushSession", value.expectedChangedReason.rawValue])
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

    /// A Streak Keeper purchase reads the ledger for the balance. The unknown entry counts.
    @Test
    func aStreakKeeperRedemptionCountsAnUnknownEntry() throws {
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
            // With the unknown 5 tokens, the balance is exactly the cost.
            try #sql("""
                UPDATE \(TokenLedgerEntry.self) SET \(quote: "amount") = \(bind: RewardItem.streakKeeper.cost - 5)
                WHERE \(quote: "id") = \(bind: knownEntryID.uuidString.lowercased())
                """).execute(db)
        }

        try redeemStreakKeeper(for: unknownValueProfileID, now: testNow, calendar: testCalendar)

        #expect(storedTokenBalance(for: unknownValueProfileID) == 0)
        #expect(try database.read { db in try UnknownStoredValue.ledgerReason.storedTexts(in: db) }.contains("futureReason"))
    }
    /// The edit form holds the unknown value. A save that does not change the picker writes
    /// the same text back.
    @Test(arguments: UnknownStoredValue.profileColumns)
    func theEditFormKeepsTheUnknownText(_ value: UnknownStoredValue) async throws {
        try seed(value)
        let profile = try #require(storedProfile(unknownValueProfileID))
        let viewModel = ProfileCreationViewModel(existingProfile: profile, dismiss: {})
        #expect(viewModel.state.imageRevealStyle.rawValue == value.expectedProfile.imageRevealStyle.rawValue)
        #expect(viewModel.state.tintColor.rawValue == value.expectedProfile.tintColor.rawValue)

        viewModel.state.name = "Emma Rose"
        await viewModel.saveButtonTapped()

        #expect(storedProfile(unknownValueProfileID)?.name == "Emma Rose")
        #expect(try await database.read { db in try value.storedTexts(in: db) } == [value.text])
    }

    /// A parent who picks a known value makes a real choice, and the save writes it.
    @Test(arguments: UnknownStoredValue.profileColumns)
    func aPickInTheEditFormReplacesTheUnknownText(_ value: UnknownStoredValue) async throws {
        try seed(value)
        let profile = try #require(storedProfile(unknownValueProfileID))
        let viewModel = ProfileCreationViewModel(existingProfile: profile, dismiss: {})

        viewModel.state.imageRevealStyle = .fade
        viewModel.state.tintColor = .green
        await viewModel.saveButtonTapped()

        let picked = value == .revealStyle ? "Fade" : "Green"
        #expect(try await database.read { db in try value.storedTexts(in: db) } == [picked])
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func aProfileUpdateWithTheStoredValuesKeepsTheText(_ value: UnknownStoredValue) throws {
        try seed(value)
        let profile = try #require(storedProfile(unknownValueProfileID))
        var edit = ProfileEdit(profile)
        edit.name = "Emma Rose"

        let saved = try database.write { db in try ProfileWrites.update(id: unknownValueProfileID, with: edit, in: db) }

        #expect(saved?.name == "Emma Rose")
        #expect(try database.read { db in try value.storedTexts(in: db) } == [value.text])
    }

    @Test(arguments: UnknownStoredValue.profileColumns)
    func aMilestoneRecordWriteKeepsTheText(_ value: UnknownStoredValue) throws {
        try seed(value)

        setMilestoneRecord(
            StreakMilestoneCalculations.Record(milestone: 7, streakStart: .testDay(-7, hour: 0)),
            for: unknownValueProfileID
        )

        #expect(milestoneRecord(for: unknownValueProfileID).milestone == 7)
        #expect(try database.read { db in try value.storedTexts(in: db) } == [value.text])
    }

    /// A brush adds ledger entries. It does not change an entry that is already stored.
    @Test
    func aBrushKeepsAnUnknownLedgerReason() throws {
        try seed(.ledgerReason)

        let save = try saveBrush(
            BrushingEvent.Draft(profileID: unknownValueProfileID, timestamp: .testDay(0, hour: 20)),
            now: .testDay(0, hour: 20),
            calendar: testCalendar
        )

        #expect(!save.ledgerEntries.isEmpty)
        let reasons = try database.read { db in try UnknownStoredValue.ledgerReason.storedTexts(in: db) }
        #expect(reasons.filter { $0 == "futureReason" }.count == 1)
        #expect(storedTokenBalance(for: unknownValueProfileID) == 25 + save.ledgerEntries.map(\.amount).reduce(0, +))
    }

    #if DEBUG_MENU
    @Test(arguments: UnknownStoredValue.profileColumns)
    func theDebugDuplicateCopiesTheText(_ value: UnknownStoredValue) throws {
        try seed(value)
        let viewModel = DebugMenuViewModel(
            navigationStore: NavigationStore(),
            notificationScheduler: FakeNotificationScheduler(),
            appVersion: "1.0",
            buildNumber: "7",
            dismiss: {}
        )

        viewModel.duplicateProfileButtonTapped(id: unknownValueProfileID)

        #expect(viewModel.state.statusMessage == "Added Emma COPY.")
        #expect(try database.read { db in try value.storedTexts(in: db) } == [value.text, value.text])
    }
    #endif
}

// MARK: - Legacy migration

/// The legacy defaults JSON is older than any new case, so the migration keeps its old
/// fallbacks for a text that it does not know.
@MainActor
@Suite(.dependencies {
    let legacy = LegacyProfile(
        id: UUID(-1), name: "Legacy", birthday: testBirthday, avatarImageData: nil,
        selectedAlbumIdentifier: nil, imageRevealStyle: "Sparkle", tintColor: "Teal",
        brushingEvents: [], brushingReminder: .default
    )
    $0.keyValueStore = FakeKeyValueStore(data: ["brushing.profiles": try JSONEncoder().encode([legacy])])
    try $0.bootstrapDatabase()
})
struct UnknownStoredValueLegacyMigrationTests {
    @Test
    func theLegacyMigrationKeepsItsFallbacks() throws {
        let profile = try #require(storedProfile(UUID(-1)))

        #expect(profile.imageRevealStyle.isKnown)
        #expect(profile.imageRevealStyle == .bubbles)
        #expect(profile.tintColor.isKnown)
        #expect(profile.tintColor == .blue)
    }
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

    private func importBackup(_ package: URL, in folder: TemporaryDirectory) throws {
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

    private func importExport(_ data: Data, in folder: TemporaryDirectory) throws {
        try DataTransfer.importExport(
            data,
            into: database,
            safetyBackupDirectory: folder.url.appending(path: "Safety"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }

    /// The automatic backups are the safety net, so a backup with a synced unknown value must
    /// stage and restore on this device with the same text.
    @Test(arguments: UnknownStoredValue.allCases)
    func aBackupWithAnUnknownValueStagesAndRestores(_ value: UnknownStoredValue) throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try seedUnknownValueRows(value, in: db) }
        let package = try writeBackup(in: folder, named: "Unknown")
        try database.write { db in try Profile.delete().execute(db) }

        let summary = try DataTransfer.inspectBackup(at: package, workDir: folder.url.appending(path: "Inspect"))
        try importBackup(package, in: folder)

        #expect(summary.profileCount == 1)
        #expect(try database.read { db in try value.storedTexts(in: db) }.contains(value.text))
        #expect(allProfiles() == [value.expectedProfile])
    }

    @Test(arguments: UnknownStoredValue.allCases)
    func aRestoreOverALiveUnknownValueSucceeds(_ value: UnknownStoredValue) throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try seedUnknownValueRows(.revealStyle, in: db) }
        try database.write { db in
            try #sql("UPDATE \(Profile.self) SET \(quote: "imageRevealStyle") = 'Flip'").execute(db)
        }
        let package = try writeBackup(in: folder, named: "Good")
        try database.write { db in try value.store(in: db) }

        try importBackup(package, in: folder)

        let texts = try database.read { db in try value.storedTexts(in: db) }
        #expect(!texts.contains(value.text))
        #expect(allProfiles() == [UnknownStoredValue.ledgerReason.expectedProfile])
    }

    @Test(arguments: UnknownStoredValue.allCases)
    func aJSONImportOverALiveUnknownValueSucceeds(_ value: UnknownStoredValue) throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try seedUnknownValueRows(.revealStyle, in: db) }
        try database.write { db in
            try #sql("UPDATE \(Profile.self) SET \(quote: "imageRevealStyle") = 'Flip'").execute(db)
        }
        let data = try DataTransfer.exportData(from: database)
        try database.write { db in try value.store(in: db) }

        try importExport(data, in: folder)

        let texts = try database.read { db in try value.storedTexts(in: db) }
        #expect(!texts.contains(value.text))
        #expect(allProfiles() == [UnknownStoredValue.ledgerReason.expectedProfile])
    }

    /// A version 2 file keeps the unknown text of each enum. An export, then an import into an
    /// empty database, gives the same texts.
    @Test(arguments: UnknownStoredValue.allCases)
    func aJSONRoundTripKeepsTheText(_ value: UnknownStoredValue) throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try seedUnknownValueRows(value, in: db) }
        let data = try DataTransfer.exportData(from: database)
        try database.write { db in try Profile.delete().execute(db) }

        try importExport(data, in: folder)

        #expect(try database.read { db in try value.storedTexts(in: db) }.contains(value.text))
        #expect(allProfiles() == [value.expectedProfile])
    }

    /// A restore of a backup with the same unknown texts writes no row, so iCloud sync sends
    /// nothing.
    @Test(arguments: UnknownStoredValue.allCases)
    func aRestoreOfTheSameUnknownTextsWritesNothing(_ value: UnknownStoredValue) throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try seedUnknownValueRows(value, in: db) }
        let package = try writeBackup(in: folder, named: "Same")
        try database.write { db in
            try #sql("CREATE TEMP TABLE writeLog (tableName TEXT)").execute(db)
            for table in GlistenSync.tableNames {
                for kind in ["INSERT", "UPDATE", "DELETE"] {
                    try #sql("""
                        CREATE TEMP TRIGGER \(quote: "count_\(table)_\(kind)") AFTER \(raw: kind) ON \(quote: table)
                        BEGIN INSERT INTO writeLog (tableName) VALUES ('\(raw: table)'); END
                        """).execute(db)
                }
            }
        }

        try importBackup(package, in: folder)

        let log = try database.read { db in try #sql("SELECT tableName FROM writeLog", as: String.self).fetchAll(db) }
        #expect(log.isEmpty)
        #expect(try database.read { db in try value.storedTexts(in: db) }.contains(value.text))
    }
}
