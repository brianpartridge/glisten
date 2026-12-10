//
//  TestSupport.swift
//  GlistenTests
//
//  Shared fixed time values and fakes. No test reads the wall clock, the current calendar,
//  or the local time zone. Use `testNow` and `testCalendar`, or `Calendar.fixed(_:)`.
//

import Clocks
import ConcurrencyExtras
import Dependencies
import Foundation
import Observation
import SQLiteData
import Synchronization
import Testing
@testable import GlistenCore

extension Calendar {
    /// A Gregorian calendar in a fixed time zone, so a test does not depend on the Mac's settings.
    static func fixed(_ timeZoneIdentifier: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }
}

/// The fixed "now" for tests: 2026-11-10 10:40:00 UTC. It is a whole number of seconds, so date
/// math is exact. It is late enough in the day that "now minus a few hours" is still today.
let testNow = Date(timeIntervalSinceReferenceDate: 816_000_000)

/// The fixed calendar for tests: Gregorian in UTC.
let testCalendar = Calendar.fixed()

/// A fixed birthday for tests that do not test birthdays: 2020-01-06 UTC.
/// It is not on the day of `testNow`, so no birthday message shows.
let testBirthday = Date(timeIntervalSinceReferenceDate: 600_000_000)

extension Date {
    /// `testNow` on the given day offset, at the given time of day in `testCalendar`.
    static func testDay(_ dayOffset: Int, hour: Int = 12, minute: Int = 0) -> Date {
        let day = testCalendar.date(byAdding: .day, value: dayOffset, to: testNow)!
        return testCalendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }
}

/// Drives the brush timer in tests. Moves the test clock and the date dependency together,
/// in 0.1 s steps, which is the interval of the brush timer. Starts at `testNow`.
final class BrushTime: Sendable {
    let clock = TestClock()
    private let elapsedMilliseconds = LockIsolated(0)

    var now: Date {
        testNow.addingTimeInterval(Double(elapsedMilliseconds.value) / 1_000)
    }

    func advance(seconds: Double) async {
        let steps = Int((seconds * 10).rounded())
        for _ in 0..<steps {
            elapsedMilliseconds.withValue { $0 += 100 }
            await clock.advance(by: .milliseconds(100))
        }
    }

    /// Moves only the date, with no clock tick. This is the gap between two timer ticks.
    func advanceDateOnly(seconds: Double) {
        elapsedMilliseconds.withValue { $0 += Int((seconds * 1_000).rounded()) }
    }
}

/// The number of tests that run in `withSerialTestExecutor` now.
private let serialTestExecutorUsers = Mutex(0)

/// Runs `operation` with each global executor job on the main serial executor, so the timer
/// task and the `TestClock` steps run in a fixed order. Use this, not `withMainSerialExecutor`.
///
/// The executor hook is one global value for the process. `withMainSerialExecutor` saves the
/// value at its start and puts it back at its end. Serialized suites still run in parallel
/// with other suites. So a test that ends turns the hook off while another test still needs
/// it, and the timer ticks of that test then run on other threads, behind the clock steps.
/// This function counts its users. It turns the hook on for the first user and off after the
/// last user, so the hook stays on while any test needs it.
@MainActor
func withSerialTestExecutor(_ operation: @MainActor () async throws -> Void) async rethrows {
    serialTestExecutorUsers.withLock { users in
        if users == 0 { uncheckedUseMainSerialExecutor = true }
        users += 1
    }
    defer {
        serialTestExecutorUsers.withLock { users in
            users -= 1
            if users == 0 { uncheckedUseMainSerialExecutor = false }
        }
    }
    try await operation()
}

// MARK: - Files

extension Tag {
    /// A test that writes real files, because a file is its subject: `VACUUM INTO`, the page
    /// copy, the package layout, a staged copy that SQLite opens, or the `SyncEngine`
    /// metadatabase. Its suite sets `$0.fileSystem = RealFileSystem()`. Other tests use the
    /// `FakeFileSystem` test value. Run only these tests with `swift test --filter` on their
    /// suite names, or skip them in the Xcode test plan by tag.
    @Tag static var io: Self
}

/// Writes a complete fake backup package at `packageURL` in `fileSystem`: a database file with
/// `database` as its bytes and a manifest with their hash. SQLite cannot open the database, so
/// use it only for the checks before the open: the manifest, the names, and the prune.
/// - Returns: `packageURL`.
@discardableResult
func writeFakePackage(
    at packageURL: URL,
    in fileSystem: FakeFileSystem,
    profileCount: Int = 1,
    createdAt: Date = testNow,
    database: Data = Data("fake database".utf8)
) throws -> URL {
    try fileSystem.createDirectory(at: packageURL, withIntermediateDirectories: false)
    try fileSystem.write(database, to: packageURL.appending(path: BackupPackage.databaseFilename))
    let manifest = BackupManifest(
        formatVersion: BackupPackage.formatVersion,
        createdAt: ExportV2.dateString(from: createdAt),
        appVersion: "1.0",
        appBuild: "1",
        migrations: GlistenSchema.migrationIdentifiers,
        profileCount: profileCount,
        brushingEventCount: 0,
        tokenLedgerEntryCount: 0,
        databaseFilename: BackupPackage.databaseFilename,
        databaseSHA256: try BackupPackage.sha256(
            of: packageURL.appending(path: BackupPackage.databaseFilename),
            fileSystem: fileSystem
        )
    )
    try fileSystem.write(JSONEncoder().encode(manifest), to: packageURL.appending(path: BackupPackage.manifestFilename))
    return packageURL
}

/// A new, empty folder in the temporary directory for one test. Call `remove()` in a `defer`.
/// Backup tests may write files only here. A test that uses it has the `.io` tag.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "GlistenTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    deinit {
        remove()
    }
}

/// The database of the running test, `@Dependency(\.defaultDatabase)`.
var currentDatabase: any DatabaseWriter {
    @Dependency(\.defaultDatabase) var database
    return database
}

/// The profiles in `currentDatabase`, in list order. A test reads them after a write, because
/// a fetch value arrives later.
func storedProfiles() throws -> [Profile] {
    try currentDatabase.read { db in try Profile.inListOrder.fetchAll(db) }
}

/// The profiles in `currentDatabase`, in list order. A failure records an issue at the caller
/// and gives no profiles.
func allProfiles(sourceLocation: SourceLocation = #_sourceLocation) -> [Profile] {
    recordingIssue(sourceLocation) { try storedProfiles() } ?? []
}

/// One profile in `currentDatabase`, or nil when it is not there.
func storedProfile(_ id: Profile.ID, sourceLocation: SourceLocation = #_sourceLocation) -> Profile? {
    recordingIssue(sourceLocation) {
        try currentDatabase.read { db in try Profile.find(id).fetchOne(db) }
    } ?? nil
}

/// A test id for a row that one call site makes many times, for example an event in a loop
/// over days and hours. Give each call site its own `site` number, so two sites never make the
/// same id. The id is negative, as each test id is (see "Test ids" in `AGENTS.md`). `day` is a
/// day offset from -1000 to 1000, and `hour` is from 0 to 23.
func testID(site: Int, day: Int = 0, hour: Int = 0) -> UUID {
    UUID(-(site * 100_000 + (day + 1_000) * 24 + hour))
}

/// Inserts a profile with `ProfileWrites.insert` and returns the stored row. A draft with no id
/// gets its id from the `uuid()` default. A failure records an issue at the caller and returns
/// nil.
@discardableResult
func insertProfile(
    _ profile: Profile.Draft,
    albumSelection: AlbumSelectionChange? = nil,
    into database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) -> Profile? {
    recordingIssue(sourceLocation) {
        try database.write { db in try ProfileWrites.insert(profile, albumSelection: albumSelection, in: db) }
    }
}

/// Inserts a profile with a known id. See `insertProfile(_:albumSelection:into:sourceLocation:)`.
func insertProfile(
    _ profile: Profile,
    albumSelection: AlbumSelectionChange? = nil,
    into database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    insertProfile(Profile.Draft(profile), albumSelection: albumSelection, into: database, sourceLocation: sourceLocation)
}

/// Updates a profile with `ProfileWrites.update`. Returns the stored profile, or nil when it is
/// not in the database. A failure records an issue at the caller.
@discardableResult
func updateProfile(
    id: Profile.ID,
    with edit: ProfileEdit,
    sourceLocation: SourceLocation = #_sourceLocation
) -> Profile? {
    recordingIssue(sourceLocation) {
        try currentDatabase.write { db in try ProfileWrites.update(id: id, with: edit, in: db) }
    } ?? nil
}

/// Writes the fields of `profile` that the edit screen owns.
@discardableResult
func updateProfile(_ profile: Profile, sourceLocation: SourceLocation = #_sourceLocation) -> Profile? {
    updateProfile(id: profile.id, with: ProfileEdit(profile), sourceLocation: sourceLocation)
}

/// Deletes a profile with `ProfileWrites.delete`. A failure records an issue at the caller.
func deleteProfile(_ profile: Profile, sourceLocation: SourceLocation = #_sourceLocation) {
    recordingIssue(sourceLocation) {
        try currentDatabase.write { db in try ProfileWrites.delete(profile.id, in: db) }
    }
}

/// The events of one profile in `currentDatabase`, the newest first.
func storedEvents(for profileID: Profile.ID, sourceLocation: SourceLocation = #_sourceLocation) -> [BrushingEvent] {
    recordingIssue(sourceLocation) {
        try currentDatabase.read { db in try BrushingEvent.forProfile(profileID).fetchAll(db) }
    } ?? []
}

/// The ledger entries of one profile in `currentDatabase`, the newest first.
func storedLedgerEntries(
    for profileID: Profile.ID,
    sourceLocation: SourceLocation = #_sourceLocation
) -> [TokenLedgerEntry] {
    recordingIssue(sourceLocation) {
        try currentDatabase.read { db in try TokenLedgerEntry.forProfile(profileID).fetchAll(db) }
    } ?? []
}

/// The token balance of one profile in `currentDatabase`. `log` gets the overflow error.
func storedTokenBalance(
    for profileID: Profile.ID,
    log: GlistenLog = .none,
    sourceLocation: SourceLocation = #_sourceLocation
) -> Int {
    TokenLedger.balance(of: storedLedgerEntries(for: profileID, sourceLocation: sourceLocation), log: log)
}

/// The most recent broken streak of one profile that a Streak Keeper could repair, if any.
func streakKeeperOpportunity(
    for profileID: Profile.ID,
    now: Date,
    calendar: Calendar,
    sourceLocation: SourceLocation = #_sourceLocation
) -> StreakKeeperCalculations.Opportunity? {
    StreakKeeperCalculations.opportunity(
        events: storedEvents(for: profileID, sourceLocation: sourceLocation),
        referenceDate: now,
        calendar: calendar
    )
}

/// Runs `operation`. A thrown error records an issue at `sourceLocation` and gives nil.
private func recordingIssue<T>(_ sourceLocation: SourceLocation, _ operation: () throws -> T) -> T? {
    do {
        return try operation()
    } catch {
        Issue.record(error, sourceLocation: sourceLocation)
        return nil
    }
}

extension DataTransfer {
    /// Imports a JSON export into `currentDatabase`. The safety backup goes into a temporary
    /// folder that is removed at once. Tests of the safety backup call the full method.
    @discardableResult
    static func importExport(_ data: Data) throws -> ImportResult {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        return try importExport(
            data,
            into: currentDatabase,
            safetyBackupDirectory: directory.url,
            now: testNow,
            appVersion: "1.0",
            appBuild: "1"
        )
    }
}

// MARK: - Test rows

/// Inserts an event with `EventWrites.insert` and returns the stored row. A draft with no id
/// gets its id from the `uuid()` default. A failure records an issue at the caller and returns
/// nil.
@discardableResult
func insertEvent(
    _ event: BrushingEvent.Draft,
    into database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) -> BrushingEvent? {
    recordingIssue(sourceLocation) {
        try database.write { db in try EventWrites.insert(event, in: db) }
    }
}

/// Inserts an event with a known id. See `insertEvent(_:into:sourceLocation:)`.
func insertEvent(
    _ event: BrushingEvent,
    into database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    insertEvent(BrushingEvent.Draft(event), into: database, sourceLocation: sourceLocation)
}

/// Inserts ledger entries with `LedgerWrites.insert` and returns the stored rows. A draft with no
/// id gets its id from the `uuid()` default. A failure records an issue at the caller.
@discardableResult
func insertLedgerEntries(
    _ entries: [TokenLedgerEntry.Draft],
    into database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) -> [TokenLedgerEntry] {
    recordingIssue(sourceLocation) {
        try database.write { db in try LedgerWrites.insert(entries, in: db) }
    } ?? []
}

/// Inserts ledger entries with known ids. See `insertLedgerEntries(_:into:sourceLocation:)`.
func insertLedgerEntries(
    _ entries: [TokenLedgerEntry],
    into database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    insertLedgerEntries(entries.map(TokenLedgerEntry.Draft.init), into: database, sourceLocation: sourceLocation)
}

/// Deletes an event with `EventWrites.delete`. A failure records an issue at the caller.
func deleteEvent(
    _ event: BrushingEvent,
    from database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    do {
        try database.write { db in try EventWrites.delete(event.id, in: db) }
    } catch {
        Issue.record(error, sourceLocation: sourceLocation)
    }
}

/// The milestone record of a profile, read with `StreakMilestoneWrites.record`. A missing
/// profile or a failed read records an issue at the caller and gives `.none`.
func milestoneRecord(
    for profileID: Profile.ID,
    in database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) -> StreakMilestoneCalculations.Record {
    do {
        guard let record = try database.read({ db in try StreakMilestoneWrites.record(for: profileID, in: db) })
        else {
            Issue.record("The profile is not in the database.", sourceLocation: sourceLocation)
            return .none
        }
        return record
    } catch {
        Issue.record(error, sourceLocation: sourceLocation)
        return .none
    }
}

/// Stores a milestone record with `StreakMilestoneWrites.setRecord`. A failure records an
/// issue at the caller.
func setMilestoneRecord(
    _ record: StreakMilestoneCalculations.Record,
    for profileID: Profile.ID,
    in database: any DatabaseWriter = currentDatabase,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    do {
        try database.write { db in try StreakMilestoneWrites.setRecord(record, for: profileID, in: db) }
    } catch {
        Issue.record(error, sourceLocation: sourceLocation)
    }
}

/// Saves a brush in one write transaction, as `BrushingActivityViewModel` does. The database
/// gives the ids.
func saveBrush(_ event: BrushingEvent.Draft, now: Date, calendar: Calendar) throws -> BrushSave {
    try currentDatabase.write { db in
        try BrushSave.write(event, now: now, calendar: calendar, in: db)
    }
}

/// Redeems a Streak Keeper in one write transaction, as `RewardsShopViewModel` does. The
/// database gives the ids.
@discardableResult
func redeemStreakKeeper(
    for profileID: Profile.ID,
    now: Date,
    calendar: Calendar,
    log: GlistenLog = .none
) throws -> StreakKeeperWrites.Redemption {
    try currentDatabase.write { db in
        try StreakKeeperWrites.redeem(for: profileID, now: now, calendar: calendar, log: log, in: db)
    }
}

/// Records the runtime errors that a test logs, so a test does not read the system log.
/// Create the object under test inside `withDependencies { $0.glistenLog = recorder.log }`,
/// because a view model captures the log at init.
final class LogRecorder: Sendable {
    private let recorded = LockIsolated<[GlistenLog.Entry]>([])

    var entries: [GlistenLog.Entry] { recorded.value }

    var log: GlistenLog {
        GlistenLog { [recorded] entry in
            recorded.withValue { $0.append(entry) }
        }
    }
}

/// A refresh signal that the test controls. It counts the listeners and their ends.
final class ControlledRefreshSignal: Sendable {
    private struct State {
        var continuations: [AsyncStream<Void>.Continuation] = []
        var terminations = 0
    }

    private let state = Mutex(State())
    private let ended = AsyncStream.makeStream(of: Void.self)
    private let began = AsyncStream.makeStream(of: Void.self)

    /// Gives one value each time a listener starts, so a test sends a signal only after the
    /// listener can get it.
    var starts: AsyncStream<Void> {
        began.stream
    }

    /// Gives one value each time a listener ends, so a test can wait for the end.
    var terminations: AsyncStream<Void> {
        ended.stream
    }

    var listenerCount: Int {
        state.withLock { $0.continuations.count }
    }

    var terminationCount: Int {
        state.withLock { $0.terminations }
    }

    var dependency: RefreshSignal {
        RefreshSignal { [self] in
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
            continuation.onTermination = { [self] _ in
                state.withLock { $0.terminations += 1 }
                ended.continuation.yield()
            }
            state.withLock { $0.continuations.append(continuation) }
            began.continuation.yield()
            return stream
        }
    }

    func send() {
        for continuation in state.withLock({ $0.continuations }) {
            continuation.yield()
        }
    }
}

/// The longest time a test waits for a signal. A change through the database reaches the main
/// actor in a few milliseconds, so 2 seconds is a wide margin. Pass a longer `timeout` to a wait
/// only when a test has a real reason.
let defaultWaitTimeout: Duration = .seconds(2)

/// The error that a wait throws when its signal does not come in time.
struct WaitTimeoutError: Error, CustomStringConvertible {
    let description: String

    init(_ what: String, timeout: Duration, sourceLocation: SourceLocation) {
        description = "Timed out after \(timeout) waiting for \(what) at "
            + "\(sourceLocation.fileName):\(sourceLocation.line)"
    }
}

/// The deadline of a wait: a sleep of `timeout` on a real `ContinuousClock`, not the clock
/// dependency, because a test clock moves only when a test advances it.
private func sleepDeadline(_ timeout: Duration) -> @Sendable () async -> Void {
    { try? await ContinuousClock().sleep(for: timeout) }
}

/// The first result in `withDeadline`: the result of the operation, or the deadline.
private enum DeadlineOutcome<Value: Sendable>: Sendable {
    case result(Value?)
    case deadline
}

/// Runs `operation` and stops it when `deadline` returns. Returns `nil` when `operation` has no
/// result at the deadline.
///
/// The deadline task ends as soon as `operation` returns, so a wait takes only as long as its
/// signal.
///
/// The deadline uses wall time, but `operation` runs on the main actor. When parallel tests keep
/// the main actor busy, a job of `operation` can wait in the queue past the deadline, also when
/// its signal came in time. So at the deadline:
/// 1. The deadline task goes through the main actor queue one time. Each job that was already in
///    the queue runs first, for example a task that sends the signal.
/// 2. This function cancels `operation` and waits for its result. It does not drop the result.
///    A stream value that came before the cancel is still the result of `nextValue`.
@MainActor
private func withDeadline<Value: Sendable>(
    _ deadline: @escaping @Sendable () async -> Void,
    _ operation: @escaping @MainActor @Sendable () async -> Value?
) async -> Value? {
    await withTaskGroup(of: DeadlineOutcome<Value>.self) { group in
        group.addTask { .result(await operation()) }
        group.addTask {
            await deadline()
            await MainActor.run {}
            return .deadline
        }
        var result: Value?
        while let outcome = await group.next() {
            // The first outcome ends the other task: a result ends the deadline, and the deadline
            // ends the operation. The loop then waits for the result of the operation.
            group.cancelAll()
            if case .result(let value) = outcome {
                result = value
            }
        }
        return result
    }
}

/// Waits until `condition` is true, for at most `timeout`. Throws `WaitTimeoutError` after that.
///
/// It waits on `Observations`, so it wakes only when a value that `condition` reads changes. It
/// never polls. `condition` must read only observable state, for example the `state` of a view
/// model or a fake that is `@Observable`. A plain value never wakes the wait, so the wait times out.
@MainActor
func waitUntil(
    timeout: Duration = defaultWaitTimeout,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: @escaping @MainActor @Sendable () -> Bool
) async throws {
    try await waitUntil(
        timeout: timeout,
        deadline: sleepDeadline(timeout),
        sourceLocation: sourceLocation,
        condition
    )
}

/// `waitUntil` with a deadline that a test controls. `WaitHelperTests` uses it to check the last
/// check of the condition with no busy main actor and no fixed sleep. `timeout` is only for the
/// error text.
@MainActor
func waitUntil(
    timeout: Duration,
    deadline: @escaping @Sendable () async -> Void,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: @escaping @MainActor @Sendable () -> Bool
) async throws {
    let isMet = await withDeadline(deadline) { () -> Bool? in
        for await isTrue in Observations(condition) where isTrue {
            return true
        }
        return nil
    }
    // The deadline uses wall time, but a change reaches `condition` only through main actor
    // jobs. When parallel tests keep the main actor busy, a job can wait in the queue past the
    // deadline, also when its signal came in time. This function resumes on the main actor after
    // the jobs that were already in the queue at the deadline, so one last check sees each change
    // that was sent in time.
    guard isMet == true || condition() else {
        throw WaitTimeoutError("a condition", timeout: timeout, sourceLocation: sourceLocation)
    }
}

/// Waits until `task` ends, with a timeout. A task that does not end, for example a listener
/// that ignores its cancel, then fails the test in seconds and does not hang the run.
func waitForEnd(
    of task: Task<Void, Never>,
    timeout: Duration = defaultWaitTimeout,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    let (ended, continuation) = AsyncStream.makeStream(of: Void.self)
    let watcher = Task {
        await task.value
        continuation.yield()
        continuation.finish()
    }
    defer { watcher.cancel() }
    try await nextValue(of: ended, timeout: timeout, sourceLocation: sourceLocation)
}

/// Waits for the next value of `stream`, for at most `timeout`. Throws `WaitTimeoutError` after
/// that, and also when the stream finishes with no value.
///
/// A timeout cancels the wait, and the cancel finishes the stream. Use it for a stream that a
/// test reads once, for example a signal from a fake.
@MainActor
func nextValue<Element: Sendable>(
    of stream: AsyncStream<Element>,
    timeout: Duration = defaultWaitTimeout,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws -> Element {
    try await nextValue(
        of: stream,
        timeout: timeout,
        deadline: sleepDeadline(timeout),
        sourceLocation: sourceLocation
    )
}

/// `nextValue` with a deadline that a test controls. `WaitHelperTests` uses it to check a value
/// that comes just before the deadline, with no busy main actor and no fixed sleep. `timeout` is
/// only for the error text.
@MainActor
func nextValue<Element: Sendable>(
    of stream: AsyncStream<Element>,
    timeout: Duration,
    deadline: @escaping @Sendable () async -> Void,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws -> Element {
    let value = await withDeadline(deadline) { () -> Element? in
        for await value in stream {
            return value
        }
        return nil
    }
    guard let value else {
        throw WaitTimeoutError("a stream value", timeout: timeout, sourceLocation: sourceLocation)
    }
    return value
}
