//
//  NullProfileColumnsTests.swift
//  GlistenCoreTests
//
//  The profiles columns imageRevealStyle and tintColor allow NULL. A NULL reads as the default,
//  and a migration sets the stored NULLs to the defaults. Issue #91.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies {
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct NullProfileColumnsTests {
    @Dependency(\.defaultDatabase) private var database

    private let nullID = UUID(-1)
    private let setID = UUID(-2)

    private static let repairMigration = "Set NULL imageRevealStyle and tintColor in profiles to defaults"
    private static let repairPredecessor = "Add lastCelebratedMilestone to profiles"

    /// Inserts a profile with only the id, name, and birthday, so both columns are NULL.
    private func insertNullProfile(id: UUID, in db: Database) throws {
        try Profile
            .insert { ($0.id, $0.name, $0.birthday) } values: { (id, "Null", testBirthday) }
            .execute(db)
    }

    private struct StoredValues: Equatable {
        var style: String?
        var color: String?
    }

    private func storedValues(id: UUID, in db: Database) throws -> StoredValues {
        let style = try Profile.find(id).select { #sql("\($0.imageRevealStyle)", as: String?.self) }.fetchOne(db)
        let color = try Profile.find(id).select { #sql("\($0.tintColor)", as: String?.self) }.fetchOne(db)
        return StoredValues(style: style ?? nil, color: color ?? nil)
    }

    /// A database with all migrations up to the one before the repair, so a later migration
    /// does not change this fixture.
    private func olderDatabase() throws -> DatabaseQueue {
        let older = try DatabaseQueue()
        try GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        ).migrate(older, upTo: Self.repairPredecessor)
        return older
    }

    @Test
    func repairMigrationRunsRightAfterItsPredecessor() throws {
        let identifiers = GlistenSchema.migrationIdentifiers
        let predecessor = try #require(identifiers.firstIndex(of: Self.repairPredecessor))
        let repair = try #require(identifiers.firstIndex(of: Self.repairMigration))
        #expect(repair == predecessor + 1)
    }

    @Test
    func nullColumnsReadAsDefaultsAfterTheMigration() throws {
        try database.write { db in try insertNullProfile(id: nullID, in: db) }

        let profiles = try database.read { db in try Profile.all.fetchAll(db) }

        let profile = try #require(profiles.first)
        #expect(profiles.count == 1)
        #expect(profile.imageRevealStyle == .bubbles)
        #expect(profile.tintColor == .blue)
        let stored = try database.read { db in try storedValues(id: nullID, in: db) }
        #expect(stored == StoredValues(style: nil, color: nil))
    }

    @Test
    func nullColumnsReadAsDefaultsBeforeTheMigration() throws {
        let older = try olderDatabase()
        try older.write { db in try insertNullProfile(id: nullID, in: db) }

        let profiles = try older.read { db in try Profile.all.fetchAll(db) }

        let profile = try #require(profiles.first)
        #expect(profile.imageRevealStyle == .bubbles)
        #expect(profile.tintColor == .blue)
    }

    @Test
    func migrationSetsNullsToDefaultsAndChangesNoOtherRow() throws {
        let older = try olderDatabase()
        try older.write { db in
            try insertNullProfile(id: nullID, in: db)
            try Profile.insert {
                Profile(id: setID, name: "Set", birthday: testBirthday, imageRevealStyle: .fade, tintColor: .red)
            }
            .execute(db)
        }
        let setBefore = try older.read { db in try Profile.find(setID).fetchOne(db) }

        try GlistenSchema.makeMigrator(
            keyValueStore: FakeKeyValueStore(),
            dependencies: DependencyValues._current,
            eraseOnSchemaChange: false
        ).migrate(older)

        let (repaired, untouched, setAfter) = try older.read { db in
            (
                try storedValues(id: nullID, in: db),
                try storedValues(id: setID, in: db),
                try Profile.find(setID).fetchOne(db)
            )
        }
        #expect(repaired == StoredValues(style: "Bubbles", color: "Blue"))
        #expect(untouched == StoredValues(style: "Fade", color: "Red"))
        #expect(setAfter == setBefore)
    }

    /// An unknown text is not NULL. It keeps its text (issue #118).
    @Test
    func unknownValueKeepsItsText() throws {
        try database.write { db in
            try insertNullProfile(id: nullID, in: db)
            try #sql("UPDATE \(Profile.self) SET \"imageRevealStyle\" = 'Sparkles'").execute(db)
        }

        let profile = try #require(try database.read { db in try Profile.all.fetchAll(db) }.first)

        #expect(profile.imageRevealStyle == .unknown("Sparkles"))
        #expect(profile.tintColor == .blue)
    }

    @Test(.tags(.io))
    func backupWithNullColumnsStagesAndRestores() throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        try database.write { db in try insertNullProfile(id: nullID, in: db) }
        let package = try BackupPackage.write(
            from: database,
            to: folder.url.appending(path: "Null.glistenbackup"),
            now: testNow,
            appVersion: "1.0",
            appBuild: "1",
            fileSystem: RealFileSystem()
        )
        try database.write { db in try Profile.delete().execute(db) }

        let staged = try BackupPackage.stage(package, in: folder.url, fileSystem: RealFileSystem())
        try database.write { db in try BackupPackage.replaceAll(with: staged, in: db) }

        let profile = try #require(staged.profiles.first)
        #expect(staged.profiles.count == 1)
        #expect(profile.imageRevealStyle == .bubbles)
        #expect(profile.tintColor == .blue)
        let stored = try database.read { db in try storedValues(id: nullID, in: db) }
        #expect(stored == StoredValues(style: "Bubbles", color: "Blue"))
    }
}
