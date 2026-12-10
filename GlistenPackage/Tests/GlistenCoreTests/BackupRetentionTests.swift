//
//  BackupRetentionTests.swift
//  GlistenCoreTests
//
//  The manifest checks, the names, and the prune rules of backup packages, on a
//  `FakeFileSystem`. These tests write no file. The tests that need a real file are in
//  `BackupPackageTests` and have the `.io` tag.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

private let root = URL(filePath: "/Fake", directoryHint: .isDirectory)
private let work = root.appending(path: "Work", directoryHint: .isDirectory)
private let safety = root.appending(path: "Safety", directoryHint: .isDirectory)

// MARK: - Manifest checks

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct BackupManifestCheckTests {
    private let fileSystem = FakeFileSystem()
    private let package = root.appending(path: "Source.glistenbackup", directoryHint: .isDirectory)

    init() throws {
        try fileSystem.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// Expects that an inspect and an import of `package` throw `expected`, change no row, and
    /// write no safety backup.
    private func expectRejected(
        _ expected: BackupPackageError,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        insertProfile(Profile(id: UUID(-1), name: "Emma", birthday: testBirthday))
        try withDependencies {
            $0.fileSystem = fileSystem
        } operation: {
            #expect(throws: expected, sourceLocation: sourceLocation) {
                try DataTransfer.inspectBackup(at: package, workDir: work)
            }
            #expect(throws: expected, sourceLocation: sourceLocation) {
                try DataTransfer.importBackup(
                    at: package,
                    into: currentDatabase,
                    workDir: work,
                    safetyBackupDirectory: safety,
                    now: testNow,
                    appVersion: "1.0",
                    appBuild: "1"
                )
            }
        }
        #expect(allProfiles().map(\.name) == ["Emma"], sourceLocation: sourceLocation)
        #expect(!fileSystem.fileExists(at: safety), sourceLocation: sourceLocation)
    }

    private func manifestURL() -> URL {
        package.appending(path: BackupPackage.manifestFilename)
    }

    @Test
    func badHashIsRejected() throws {
        try writeFakePackage(at: package, in: fileSystem)
        var manifest = try BackupPackage.readManifest(in: package, fileSystem: fileSystem)
        manifest.databaseSHA256 = String(repeating: "0", count: 64)
        try fileSystem.write(JSONEncoder().encode(manifest), to: manifestURL())

        try expectRejected(.checksumMismatch)
    }

    @Test
    func symlinkedDatabaseIsRejectedAndTheTargetIsNotChanged() throws {
        let target = root.appending(path: "Target.sqlite")
        let targetBytes = Data("target".utf8)
        try fileSystem.write(targetBytes, to: target)
        try writeFakePackage(at: package, in: fileSystem, database: targetBytes)
        let linkedDatabase = package.appending(path: BackupPackage.databaseFilename)
        try fileSystem.removeItem(at: linkedDatabase)
        try fileSystem.createSymbolicLink(at: linkedDatabase, withDestinationURL: target)

        try expectRejected(.damaged("Its database is not a regular file."))
        #expect(try fileSystem.contents(of: target) == targetBytes)
        #expect(fileSystem.node(at: linkedDatabase) == .symbolicLink(target))
    }

    @Test
    func missingManifestIsRejected() throws {
        try writeFakePackage(at: package, in: fileSystem)
        try fileSystem.removeItem(at: manifestURL())

        try expectRejected(.notABackup)
    }

    @Test
    func missingDatabaseIsRejected() throws {
        try writeFakePackage(at: package, in: fileSystem)
        try fileSystem.removeItem(at: package.appending(path: BackupPackage.databaseFilename))

        try expectRejected(.damaged("It has no database."))
    }

    @Test
    func unknownFormatVersionIsRejected() throws {
        try writeFakePackage(at: package, in: fileSystem)
        try fileSystem.write(Data(#"{"formatVersion": 99, "somethingNew": true}"#.utf8), to: manifestURL())

        try expectRejected(.unsupportedFormatVersion(99))
    }

    @Test
    func garbageFileIsRejected() throws {
        try fileSystem.write(Data("not a package".utf8), to: package)

        try expectRejected(.notABackup)
    }

    @Test
    func garbageManifestIsRejected() throws {
        try writeFakePackage(at: package, in: fileSystem)
        try fileSystem.write(Data([0xFF, 0x00, 0x13]), to: manifestURL())

        try expectRejected(.notABackup)
    }

    @Test
    func otherDatabaseFilenameIsRejected() throws {
        try writeFakePackage(at: package, in: fileSystem)
        var manifest = try BackupPackage.readManifest(in: package, fileSystem: fileSystem)
        manifest.databaseFilename = "Other.sqlite"
        try fileSystem.write(JSONEncoder().encode(manifest), to: manifestURL())

        try expectRejected(.damaged("Its description file cannot be read."))
    }

    @Test
    func stageRemovesItsCopyWhenTheChecksFail() throws {
        try writeFakePackage(at: package, in: fileSystem)

        // SQLite cannot open a file in the fake, so the stage stops after the hash check.
        #expect(throws: BackupPackageError.damaged("Its database cannot be opened.")) {
            try BackupPackage.stage(package, in: work, fileSystem: fileSystem)
        }
        #expect(try fileSystem.contentsOfDirectory(at: work).isEmpty)
        #expect(try fileSystem.contentsOfDirectory(at: package).sorted() == ["Glisten.sqlite", "manifest.json"])
    }
}

// MARK: - Safety backup names and prune

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct SafetyBackupRetentionTests {
    private let fileSystem = FakeFileSystem()

    init() throws {
        try fileSystem.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func writeSafetyBackup(at now: Date) throws -> URL {
        try BackupPackage.writeSafetyBackup(
            in: safety,
            now: now,
            prefix: BackupPackage.safetyBackupPrefix,
            keep: BackupPackage.safetyBackupLimit,
            fileSystem: fileSystem
        ) { candidate in
            try writeFakePackage(at: candidate, in: fileSystem)
        }
    }

    @Test
    func onlyTheNewestFiveSafetyBackupsAreKept() throws {
        try fileSystem.createDirectory(at: safety, withIntermediateDirectories: true)
        try fileSystem.write(Data("keep".utf8), to: safety.appending(path: "My Notes.txt"))

        var written: [URL] = []
        for minute in 0..<7 {
            written.append(try writeSafetyBackup(at: testNow.addingTimeInterval(Double(minute) * 60)))
        }

        let names = try fileSystem.contentsOfDirectory(at: safety).sorted()
        #expect(names == (written.suffix(5).map(\.lastPathComponent) + ["My Notes.txt"]).sorted())
    }

    @Test
    func aNewSafetyBackupIsKeptWhenTheClockMovedBack() throws {
        var later: [URL] = []
        for day in 1...5 {
            later.append(try writeSafetyBackup(at: testNow.addingTimeInterval(Double(day) * 86_400)))
        }
        let newest = try writeSafetyBackup(at: testNow)

        let names = try fileSystem.contentsOfDirectory(at: safety).sorted()
        #expect(names.count == 5)
        #expect(names.contains(newest.lastPathComponent))
        #expect(names == ([newest] + later.suffix(4)).map(\.lastPathComponent).sorted())
    }

    @Test
    func twoSafetyBackupsInOneMillisecondGetTwoNames() throws {
        let first = try writeSafetyBackup(at: testNow)
        let second = try writeSafetyBackup(at: testNow)

        #expect(first.lastPathComponent == "Glisten-Pre-Import-2026-11-10T10-40-00.000Z.glistenbackup")
        #expect(second.lastPathComponent == "Glisten-Pre-Import-2026-11-10T10-40-00.001Z.glistenbackup")
    }

    @Test
    func anIncompleteSafetyBackupIsRemovedAndKeepsNoPlace() throws {
        for minute in 0..<5 {
            _ = try writeSafetyBackup(at: testNow.addingTimeInterval(Double(minute) * 60))
        }
        let partial = safety.appending(path: BackupPackage.safetyBackupFilename(for: testNow.addingTimeInterval(330)))
        try fileSystem.createDirectory(at: partial, withIntermediateDirectories: false)

        let newest = try writeSafetyBackup(at: testNow.addingTimeInterval(360))

        let names = try BackupPackage.backupNames(in: safety, prefix: BackupPackage.safetyBackupPrefix, fileSystem: fileSystem)
        #expect(names.count == 5)
        #expect(names.first == newest.lastPathComponent)
        #expect(!names.contains(partial.lastPathComponent))
    }

    @Test
    func aFailedWriteGivesSafetyBackupFailed() throws {
        // A file where the folder must be, so the folder cannot be made.
        try fileSystem.write(Data("blocked".utf8), to: safety)

        #expect {
            try writeSafetyBackup(at: testNow)
        } throws: { error in
            guard case .safetyBackupFailed = error as? BackupPackageError else { return false }
            return true
        }
    }

    @Test
    func jsonImportStopsWhenTheSafetyBackupFails() throws {
        insertProfile(Profile(id: UUID(-1), name: "Emma", birthday: testBirthday))
        try fileSystem.write(Data("blocked".utf8), to: safety)
        let json = try JSONSerialization.data(withJSONObject: [[
            "id": UUID(-100).uuidString,
            "name": "Ada",
            "birthday": 0.0,
            "imageRevealStyle": "Bubbles",
            "tintColor": "Blue",
            "brushingEvents": []
        ] as [String: Any]])

        try withDependencies {
            $0.fileSystem = fileSystem
        } operation: {
            #expect {
                try DataTransfer.importExport(
                    json,
                    into: currentDatabase,
                    safetyBackupDirectory: safety,
                    now: testNow,
                    appVersion: "1.0",
                    appBuild: "1"
                )
            } throws: { error in
                guard case .safetyBackupFailed = error as? BackupPackageError else { return false }
                return true
            }
        }
        #expect(allProfiles().map(\.name) == ["Emma"])
    }

    @Test
    func badJSONWritesNoSafetyBackup() throws {
        try withDependencies {
            $0.fileSystem = fileSystem
        } operation: {
            #expect(throws: (any Error).self) {
                try DataTransfer.importExport(
                    Data("not json".utf8),
                    into: currentDatabase,
                    safetyBackupDirectory: safety,
                    now: testNow,
                    appVersion: "1.0",
                    appBuild: "1"
                )
            }
        }
        #expect(!fileSystem.fileExists(at: safety))
    }
}

// MARK: - Automatic backups

@MainActor
struct AutomaticBackupTests {
    private let fileSystem = FakeFileSystem()
    private let directory = root.appending(path: "Automatic Backups", directoryHint: .isDirectory)

    init() throws {
        try fileSystem.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// `AutomaticBackup.writeIfDue` with a writer of fake packages. `profileCount` is the
    /// count in the manifest of the new package, as the copy of the database gives it.
    private func write(at now: Date, profileCount: Int = 1) throws -> URL? {
        try AutomaticBackup.writeIfDue(in: directory, now: now, fileSystem: fileSystem) { candidate in
            try writeFakePackage(at: candidate, in: fileSystem, profileCount: profileCount, createdAt: now)
        }
    }

    private func names() throws -> [String] {
        try BackupPackage.backupNames(in: directory, prefix: BackupPackage.automaticBackupPrefix, fileSystem: fileSystem)
    }

    /// A package with a database and no manifest, as an interrupted write leaves it.
    private func writePartialPackage(at date: Date) throws -> URL {
        let partial = directory.appending(path: BackupPackage.safetyBackupFilename(
            for: date,
            prefix: BackupPackage.automaticBackupPrefix
        ))
        try fileSystem.createDirectory(at: partial, withIntermediateDirectories: false)
        try fileSystem.write(Data("partial".utf8), to: partial.appending(path: BackupPackage.databaseFilename))
        return partial
    }

    @Test
    func firstBackupIsWrittenAtOnce() throws {
        let backup = try #require(try write(at: testNow))

        #expect(backup.lastPathComponent == "Glisten-Automatic-2026-11-10T10-40-00.000Z.glistenbackup")
    }

    @Test
    func nextBackupWaitsFor24Hours() throws {
        _ = try write(at: testNow)

        #expect(try write(at: testNow.addingTimeInterval(23 * 3600)) == nil)
        #expect(try write(at: testNow.addingTimeInterval(24 * 3600)) != nil)
    }

    @Test
    func onlyTheNewestSevenAreKept() throws {
        try fileSystem.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileSystem.write(Data("other".utf8), to: directory.appending(path: "Notes.txt"))

        for day in 0..<9 {
            _ = try write(at: testNow.addingTimeInterval(Double(day) * 24 * 3600))
        }

        let names = try names()
        #expect(names.count == 7)
        #expect(names.first == "Glisten-Automatic-2026-11-18T10-40-00.000Z.glistenbackup")
        #expect(names.last == "Glisten-Automatic-2026-11-12T10-40-00.000Z.glistenbackup")
        #expect(fileSystem.fileExists(at: directory.appending(path: "Notes.txt")))
    }

    @Test
    func noBackupWhenThereAreNoProfiles() throws {
        #expect(try write(at: testNow, profileCount: 0) == nil)
        #expect(try names().isEmpty)
    }

    /// A sync delete can commit before the observation reloads `profiles`. The cache still
    /// has a profile, but the copy of the database has none. The empty backup must not be
    /// kept, and it must not push out an older good backup.
    @Test
    func emptyDatabaseWithAStaleCacheKeepsTheOldBackups() throws {
        for day in 0..<BackupPackage.automaticBackupLimit {
            _ = try write(at: testNow.addingTimeInterval(Double(day) * 24 * 3600))
        }
        let before = try names()
        #expect(before.count == BackupPackage.automaticBackupLimit)

        let later = testNow.addingTimeInterval(Double(BackupPackage.automaticBackupLimit) * 24 * 3600)
        #expect(try write(at: later, profileCount: 0) == nil)

        #expect(try names() == before)
    }

    /// An interrupted write leaves a package with no manifest. It must not stop the backups.
    @Test
    func incompleteNewestBackupDoesNotStopBackups() throws {
        _ = try write(at: testNow)
        let later = testNow.addingTimeInterval(24 * 3600)
        _ = try writePartialPackage(at: later.addingTimeInterval(-3600))

        #expect(try write(at: testNow.addingTimeInterval(23 * 3600)) == nil)
        #expect(try write(at: later) != nil)
    }

    /// An incomplete package must not use a retention place, so the limit keeps that many
    /// complete backups. The prune removes the incomplete package.
    @Test
    func incompleteBackupDoesNotPushOutACompleteBackup() throws {
        let limit = BackupPackage.automaticBackupLimit
        for day in 0..<limit {
            #expect(try write(at: testNow.addingTimeInterval(Double(day) * 24 * 3600)) != nil)
        }
        let partial = try writePartialPackage(at: testNow.addingTimeInterval(Double(limit) * 24 * 3600 - 3600))

        #expect(try write(at: testNow.addingTimeInterval(Double(limit) * 24 * 3600)) != nil)

        let names = try names()
        let complete = names.filter { BackupPackage.isComplete(directory.appending(path: $0), fileSystem: fileSystem) }
        #expect(complete.count == limit)
        #expect(names.count == limit)
        #expect(!names.contains(partial.lastPathComponent))
    }

    /// A backup whose name has a time after now, for example after a wrong clock, must not
    /// stop the backups.
    @Test
    func futureBackupDoesNotStopBackups() throws {
        _ = try write(at: testNow.addingTimeInterval(5 * 24 * 3600))

        #expect(try write(at: testNow) != nil)
        #expect(try write(at: testNow.addingTimeInterval(23 * 3600)) == nil)
    }

    @Test
    func filenameDateRoundTrips() throws {
        let name = BackupPackage.safetyBackupFilename(for: testNow, prefix: BackupPackage.automaticBackupPrefix)
        let date = try #require(BackupPackage.backupDate(fromFilename: name, prefix: BackupPackage.automaticBackupPrefix))
        #expect(date == testNow)
        #expect(BackupPackage.backupDate(
            fromFilename: "Glisten-Automatic-garbage.glistenbackup",
            prefix: BackupPackage.automaticBackupPrefix
        ) == nil)
    }
}

// MARK: - The fake

struct FakeFileSystemTests {
    private let fileSystem = FakeFileSystem()

    @Test
    func writeNeedsAFolder() throws {
        #expect(throws: FakeFileSystem.Error.noSuchItem("/Missing")) {
            try fileSystem.write(Data(), to: URL(filePath: "/Missing/File"))
        }
    }

    @Test
    func createDirectoryFollowsTheFileManagerRules() throws {
        let folder = URL(filePath: "/A/B")
        #expect(throws: FakeFileSystem.Error.noSuchItem("/A")) {
            try fileSystem.createDirectory(at: folder, withIntermediateDirectories: false)
        }
        try fileSystem.createDirectory(at: folder, withIntermediateDirectories: true)
        try fileSystem.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(throws: FakeFileSystem.Error.itemExists("/A/B")) {
            try fileSystem.createDirectory(at: folder, withIntermediateDirectories: false)
        }
        #expect(fileSystem.directoryExists(at: URL(filePath: "/A")))
    }

    @Test
    func copyAndRemoveIncludeTheContents() throws {
        try fileSystem.createDirectory(at: URL(filePath: "/A/B"), withIntermediateDirectories: true)
        try fileSystem.write(Data("x".utf8), to: URL(filePath: "/A/B/File"))

        try fileSystem.copyItem(at: URL(filePath: "/A"), to: URL(filePath: "/C"))
        try fileSystem.removeItem(at: URL(filePath: "/A"))

        #expect(try fileSystem.contents(of: URL(filePath: "/C/B/File")) == Data("x".utf8))
        #expect(!fileSystem.fileExists(at: URL(filePath: "/A/B/File")))
        #expect(try fileSystem.contentsOfDirectory(at: URL(filePath: "/")) == ["C"])
    }

    @Test
    func aLinkIsFollowedForReadsButIsNotARegularFile() throws {
        try fileSystem.write(Data("x".utf8), to: URL(filePath: "/File"))
        try fileSystem.createSymbolicLink(at: URL(filePath: "/Link"), withDestinationURL: URL(filePath: "/File"))

        #expect(try fileSystem.contents(of: URL(filePath: "/Link")) == Data("x".utf8))
        #expect(try fileSystem.isRegularFile(at: URL(filePath: "/File")))
        #expect(try !fileSystem.isRegularFile(at: URL(filePath: "/Link")))
    }
}
