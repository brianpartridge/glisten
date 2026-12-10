//
//  ExportFormat.swift
//  Glisten
//

import Foundation
import SQLiteData

// Too long. A later PR splits it. AGENTS.md "Lint" lists each such file.
// swiftlint:disable file_length

// MARK: - Format detection

/// The contents of an export file, in one of the formats that Glisten can import.
///
/// - Version 1 (legacy): a bare JSON array of `LegacyProfile`. It has profiles and events only.
/// - Version 2: a JSON object with `formatVersion: 2`. See `ExportV2`.
enum ExportFile {
    case legacy([LegacyProfile])
    case v2(ExportV2.File)

    enum FormatError: Error, LocalizedError, Equatable {
        case notAnExportFile
        case unsupportedVersion(Int)

        var errorDescription: String? {
            switch self {
            case .notAnExportFile:
                "The file is not a Glisten export."
            case .unsupportedVersion(let version):
                "The file has export format version \(version). Update Glisten to import it."
            }
        }
    }

    /// Detects the format from the JSON top-level value, then decodes that format only.
    ///
    /// An array is the legacy format. An object must name a `formatVersion` that this app knows.
    static func decode(_ data: Data) throws -> ExportFile {
        switch firstJSONCharacter(in: data) {
        case UInt8(ascii: "["):
            return .legacy(try JSONDecoder().decode([LegacyProfile].self, from: data))
        case UInt8(ascii: "{"):
            let header = try JSONDecoder().decode(VersionHeader.self, from: data)
            guard header.formatVersion == ExportV2.formatVersion else {
                throw FormatError.unsupportedVersion(header.formatVersion)
            }
            return .v2(try ExportV2.decoder().decode(ExportV2.File.self, from: data))
        default:
            throw FormatError.notAnExportFile
        }
    }

    /// The number of profiles in the file. The import confirmation shows it.
    var profileCount: Int {
        switch self {
        case .legacy(let profiles): profiles.count
        case .v2(let file): file.profiles.count
        }
    }

    private struct VersionHeader: Decodable {
        let formatVersion: Int
    }

    /// The first byte that is not JSON white space or a UTF-8 byte order mark.
    private static func firstJSONCharacter(in data: Data) -> UInt8? {
        let skipped: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D, 0xEF, 0xBB, 0xBF]
        return data.first { !skipped.contains($0) }
    }
}

// MARK: - Version 2

/// Export format version 2. These types are frozen: do not change their fields or coding keys.
///
/// Files that earlier app versions wrote stay on devices and in the Files app, and each later
/// version must still import them with the same values. A changed field or key makes such a
/// file fail to import, or import with wrong values.
///
/// The `@Table` structs are not encoded directly, so a schema change cannot change this format
/// by accident. For a new field, add a version 3 with its own types, and keep the version 2
/// decoder.
///
/// Dates are ISO 8601 strings with milliseconds, which is the precision of the database.
/// Enum values are their raw strings. Image data is Base64.
enum ExportV2 {
    static let formatVersion = 2

    /// The largest size of one ledger amount that an import accepts, as a credit or a debit.
    /// Real entries are a few tokens. The limit keeps any per-profile sum far from `Int`
    /// overflow.
    static let maximumLedgerAmount = 1_000_000

    /// Throws if a ledger amount is outside `maximumLedgerAmount`, or if a profile's running
    /// sum overflows `Int`. A bad ledger would make each balance read fail.
    static func validateLedger(_ file: File) throws {
        for profile in file.profiles {
            try validateLedger(profileID: profile.id, amounts: profile.tokenLedgerEntries.map(\.amount))
        }
    }

    /// Throws `ledgerEventMissing` if a ledger entry links to an event that the file does not
    /// have. The restore deletes each live event that the file does not have, and the foreign
    /// key then sets the link to NULL. So an entry that links to a live event that is not in
    /// the file would lose its link with no error.
    static func validateLinks(_ file: File) throws {
        let eventIDs = Set(file.profiles.flatMap { $0.brushingEvents.map(\.id) })
        for profile in file.profiles {
            for entry in profile.tokenLedgerEntries {
                if let eventID = entry.brushingEventID, !eventIDs.contains(eventID) {
                    throw ExportImportError.ledgerEventMissing(eventID)
                }
            }
        }
    }

    /// Throws if an amount is outside `maximumLedgerAmount`, or if the running sum of the
    /// amounts of one profile overflows `Int`. A backup import uses it too.
    static func validateLedger(profileID: UUID, amounts: some Sequence<Int>) throws {
        var sum = 0
        for amount in amounts {
            guard amount.magnitude <= UInt(maximumLedgerAmount) else {
                throw ExportImportError.ledgerAmountOutOfRange(amount)
            }
            let (next, overflow) = sum.addingReportingOverflow(amount)
            guard !overflow else {
                throw ExportImportError.ledgerBalanceOutOfRange(profileID)
            }
            sum = next
        }
    }

    struct File: Codable, Equatable {
        var formatVersion: Int
        var profiles: [ProfileRecord]
    }

    struct ProfileRecord: Codable, Equatable {
        var id: UUID
        var name: String
        var birthday: Date
        var avatarImageData: Data?
        var selectedAlbumIdentifier: String?
        var imageRevealStyle: String
        var tintColor: String
        var morningEnabled: Bool
        var morningHour: Int
        var morningMinute: Int
        var eveningEnabled: Bool
        var eveningHour: Int
        var eveningMinute: Int
        var lastCelebratedMilestone: Int
        var celebratedStreakStart: Date?
        var brushingEvents: [EventRecord]
        var tokenLedgerEntries: [LedgerEntryRecord]
    }

    struct EventRecord: Codable, Equatable {
        var id: UUID
        var timestamp: Date
        var photoLocalIdentifier: String?
        var isStreakKeeper: Bool
    }

    struct LedgerEntryRecord: Codable, Equatable {
        var id: UUID
        var amount: Int
        var reason: String
        var timestamp: Date
        var brushingEventID: UUID?
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dataEncodingStrategy = .base64
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(dateString(from: date))
        }
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dataDecodingStrategy = .base64
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let date = date(from: string) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Expected an ISO 8601 date with milliseconds: \(string)"
                )
            }
            return date
        }
        return decoder
    }

    /// For example `2025-11-14T06:00:00.123Z`. The value is rounded to the nearest millisecond.
    ///
    /// Foundation's ISO 8601 style truncates fractional seconds, and a date read from the
    /// database is often a little below its stored millisecond. So the milliseconds are
    /// written here, not by the style.
    static func dateString(from date: Date) -> String {
        let milliseconds = (date.timeIntervalSince1970 * 1000).rounded()
        let seconds = (milliseconds / 1000).rounded(.down)
        let fraction = Int(milliseconds - seconds * 1000)
        let whole = Date(timeIntervalSince1970: seconds).formatted(Date.ISO8601FormatStyle())
        return whole.dropLast() + String(format: ".%03dZ", fraction)
    }

    /// Parses a date from `dateString(from:)`, rounded to the nearest millisecond.
    static func date(from string: String) -> Date? {
        guard let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string)
        else { return nil }
        return Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }

    /// A date that the database stores as the same millisecond.
    ///
    /// Workaround for #46: the database formatter truncates to milliseconds, so a date exactly
    /// on a millisecond can be stored 1 ms early. Half a millisecond more makes the
    /// truncation give the right value.
    static func storedDate(_ date: Date) -> Date {
        date.addingTimeInterval(0.0005)
    }
}

// MARK: - Database

enum ExportImportError: Error, LocalizedError, Equatable {
    case unknownLedgerReason(String)
    case ledgerAmountOutOfRange(Int)
    case ledgerBalanceOutOfRange(UUID)
    case ledgerEventMissing(UUID)
    case duplicateProfileID(UUID)
    case duplicateEventID(UUID)
    case duplicateLedgerEntryID(UUID)

    var errorDescription: String? {
        switch self {
        case .unknownLedgerReason(let reason):
            "The file has an unknown token entry type: \(reason)."
        case .ledgerAmountOutOfRange(let amount):
            "The file has a token amount that is not valid: \(amount)."
        case .ledgerBalanceOutOfRange(let profileID):
            "The file has a token balance that is too large for profile \(profileID)."
        case .ledgerEventMissing(let eventID):
            "The file has a token entry that links to a brush that is not in the file: \(eventID)."
        case .duplicateProfileID(let id):
            "The file has the same profile two times: \(id)."
        case .duplicateEventID(let id):
            "The file has the same brush two times: \(id)."
        case .duplicateLedgerEntryID(let id):
            "The file has the same token entry two times: \(id)."
        }
    }
}

extension ExportV2.File {
    /// Reads all profiles, events, and token ledger entries. Call it inside one read
    /// transaction, so the export is a consistent snapshot. Each read error is thrown.
    static func snapshot(_ db: Database) throws -> Self {
        let profiles = try Profile.all.fetchAll(db)
        let events = Dictionary(
            grouping: try BrushingEvent.order(by: \.timestamp).fetchAll(db),
            by: \.profileID
        )
        let entries = Dictionary(
            grouping: try TokenLedgerEntry.order(by: \.timestamp).fetchAll(db),
            by: \.profileID
        )
        return Self(
            formatVersion: ExportV2.formatVersion,
            profiles: profiles.map { profile in
                ExportV2.ProfileRecord(
                    id: profile.id,
                    name: profile.name,
                    birthday: profile.birthday,
                    avatarImageData: profile.avatarImageData,
                    selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
                    imageRevealStyle: profile.imageRevealStyle.rawValue,
                    tintColor: profile.tintColor.rawValue,
                    morningEnabled: profile.brushingReminder.morningEnabled,
                    morningHour: profile.brushingReminder.morningHour,
                    morningMinute: profile.brushingReminder.morningMinute,
                    eveningEnabled: profile.brushingReminder.eveningEnabled,
                    eveningHour: profile.brushingReminder.eveningHour,
                    eveningMinute: profile.brushingReminder.eveningMinute,
                    lastCelebratedMilestone: profile.lastCelebratedMilestone,
                    celebratedStreakStart: profile.celebratedStreakStart,
                    brushingEvents: (events[profile.id] ?? []).map {
                        ExportV2.EventRecord(
                            id: $0.id,
                            timestamp: $0.timestamp,
                            photoLocalIdentifier: $0.photoLocalIdentifier,
                            isStreakKeeper: $0.isStreakKeeper
                        )
                    },
                    tokenLedgerEntries: (entries[profile.id] ?? []).map {
                        ExportV2.LedgerEntryRecord(
                            id: $0.id,
                            amount: $0.amount,
                            reason: $0.reason.rawValue,
                            timestamp: $0.timestamp,
                            brushingEventID: $0.brushingEventID
                        )
                    }
                )
            }
        )
    }
}

extension ExportFile {
    /// Makes the database hold exactly the profiles, events, and ledger entries of the file,
    /// and writes only the rows that differ.
    ///
    /// Call it inside one write transaction, so an error leaves the database unchanged.
    /// A new row is inserted with its columns named, so a column that the format does not
    /// have gets its database default. A row that is already in the database gets
    /// `find(id).update` of only the columns that the format carries, and only when a value
    /// differs. Then the live rows that the file does not have are deleted: ledger entries,
    /// then events, then profiles. The legacy format has no ledger, so all ledger entries go.
    func replaceAll(in db: Database) throws { // swiftlint:disable:this cyclomatic_complexity function_body_length
        try validateUniqueIDs()
        if case .v2(let file) = self {
            try ExportV2.validateLedger(file)
            try ExportV2.validateLinks(file)
        }
        let liveProfiles = Dictionary(uniqueKeysWithValues: try Profile.fetchAll(db).map { ($0.id, $0) })
        let liveEvents = Dictionary(uniqueKeysWithValues: try BrushingEvent.fetchAll(db).map { ($0.id, $0) })
        let liveEntries = Dictionary(uniqueKeysWithValues: try TokenLedgerEntry.fetchAll(db).map { ($0.id, $0) })
        var keep: (profiles: Set<UUID>, events: Set<UUID>, entries: Set<UUID>) = ([], [], [])

        switch self {
        case .legacy(let profiles):
            for legacy in profiles {
                keep.profiles.insert(legacy.id)
                try Self.writeLegacyProfile(legacy, live: liveProfiles[legacy.id], in: db)
            }
            for legacy in profiles {
                for event in legacy.brushingEvents {
                    keep.events.insert(event.id)
                    try Self.writeEvent(
                        id: event.id,
                        profileID: legacy.id,
                        timestamp: event.timestamp,
                        photoLocalIdentifier: event.photoLocalIdentifier,
                        isStreakKeeper: nil,
                        live: liveEvents[event.id],
                        in: db
                    )
                }
            }
        case .v2(let file):
            for profile in file.profiles {
                keep.profiles.insert(profile.id)
                try Self.writeProfile(profile, live: liveProfiles[profile.id], in: db)
            }
            // Write all events before the ledger, because a ledger entry can link to an event.
            for profile in file.profiles {
                for event in profile.brushingEvents {
                    keep.events.insert(event.id)
                    try Self.writeEvent(
                        id: event.id,
                        profileID: profile.id,
                        timestamp: event.timestamp,
                        photoLocalIdentifier: event.photoLocalIdentifier,
                        isStreakKeeper: event.isStreakKeeper,
                        live: liveEvents[event.id],
                        in: db
                    )
                }
            }
            for profile in file.profiles {
                for entry in profile.tokenLedgerEntries {
                    guard let reason = TokenLedgerReason(rawValue: entry.reason) else {
                        throw ExportImportError.unknownLedgerReason(entry.reason)
                    }
                    keep.entries.insert(entry.id)
                    try Self.writeLedgerEntry(
                        entry,
                        profileID: profile.id,
                        reason: reason,
                        live: liveEntries[entry.id],
                        in: db
                    )
                }
            }
        }

        try RestoreComparison.deleteRows(
            notIn: keep,
            live: (Set(liveProfiles.keys), Set(liveEvents.keys), Set(liveEntries.keys)),
            in: db
        )
    }

    /// Throws if one profile, event, or ledger entry id is in the file more than one time,
    /// across all profiles. When the row is already in the database, the second copy updates it
    /// with no error, so the check runs before any write.
    func validateUniqueIDs() throws {
        let profileIDs: [UUID]
        let eventIDs: [UUID]
        let entryIDs: [UUID]
        switch self {
        case .legacy(let profiles):
            profileIDs = profiles.map(\.id)
            eventIDs = profiles.flatMap { $0.brushingEvents.map(\.id) }
            entryIDs = []
        case .v2(let file):
            profileIDs = file.profiles.map(\.id)
            eventIDs = file.profiles.flatMap { $0.brushingEvents.map(\.id) }
            entryIDs = file.profiles.flatMap { $0.tokenLedgerEntries.map(\.id) }
        }
        try Self.validateUniqueIDs(profileIDs: profileIDs, eventIDs: eventIDs, entryIDs: entryIDs)
    }

    /// Throws if one profile, event, or ledger entry id is in its list more than one time.
    /// The JSON import and the backup restore both use it before any write.
    static func validateUniqueIDs(profileIDs: [UUID], eventIDs: [UUID], entryIDs: [UUID]) throws {
        if let id = firstDuplicate(in: profileIDs) { throw ExportImportError.duplicateProfileID(id) }
        if let id = firstDuplicate(in: eventIDs) { throw ExportImportError.duplicateEventID(id) }
        if let id = firstDuplicate(in: entryIDs) { throw ExportImportError.duplicateLedgerEntryID(id) }
    }

    private static func firstDuplicate(in ids: [UUID]) -> UUID? {
        var seen = Set<UUID>()
        return ids.first { !seen.insert($0).inserted }
    }

    private static func writeProfile(_ profile: ExportV2.ProfileRecord, live: Profile?, in db: Database) throws {
        let imageRevealStyle = ImageRevealStyle(rawValue: profile.imageRevealStyle) ?? .bubbles
        let tintColor = ProfileColor(rawValue: profile.tintColor) ?? .blue
        let reminder = BrushingReminder(
            morningEnabled: profile.morningEnabled,
            morningHour: profile.morningHour,
            morningMinute: profile.morningMinute,
            eveningEnabled: profile.eveningEnabled,
            eveningHour: profile.eveningHour,
            eveningMinute: profile.eveningMinute
        )
        guard let live else {
            try insertProfile(profile, in: db)
            return
        }
        var restored = live
        restored.name = profile.name
        restored.birthday = profile.birthday
        restored.avatarImageData = profile.avatarImageData
        restored.selectedAlbumIdentifier = profile.selectedAlbumIdentifier
        restored.imageRevealStyle = imageRevealStyle
        restored.tintColor = tintColor
        restored.brushingReminder = reminder
        restored.lastCelebratedMilestone = profile.lastCelebratedMilestone
        restored.celebratedStreakStart = profile.celebratedStreakStart
        guard !RestoreComparison.isEqual(live, restored) else { return }
        try Profile.find(profile.id).update {
            $0.name = profile.name
            $0.birthday = ExportV2.storedDate(profile.birthday)
            $0.avatarImageData = profile.avatarImageData
            $0.selectedAlbumIdentifier = profile.selectedAlbumIdentifier
            $0.imageRevealStyle = imageRevealStyle
            $0.tintColor = tintColor
            $0.brushingReminder = reminder
            $0.lastCelebratedMilestone = profile.lastCelebratedMilestone
            $0.celebratedStreakStart = profile.celebratedStreakStart.map(ExportV2.storedDate)
        }
        .execute(db)
    }

    /// The legacy format has no milestone record. A new profile gets the database defaults,
    /// and a profile that is already in the database keeps its record.
    private static func writeLegacyProfile(_ legacy: LegacyProfile, live: Profile?, in db: Database) throws {
        let imageRevealStyle = ImageRevealStyle(rawValue: legacy.imageRevealStyle) ?? .bubbles
        let tintColor = ProfileColor(rawValue: legacy.tintColor) ?? .blue
        let legacyReminder = legacy.brushingReminder
        let reminder = BrushingReminder(
            morningEnabled: legacyReminder.morningEnabled,
            morningHour: legacyReminder.morningHour,
            morningMinute: legacyReminder.morningMinute,
            eveningEnabled: legacyReminder.eveningEnabled,
            eveningHour: legacyReminder.eveningHour,
            eveningMinute: legacyReminder.eveningMinute
        )
        guard let live else {
            try insertLegacy(legacy, in: db)
            return
        }
        var restored = live
        restored.name = legacy.name
        restored.birthday = legacy.birthday
        restored.avatarImageData = legacy.avatarImageData
        restored.selectedAlbumIdentifier = legacy.selectedAlbumIdentifier
        restored.imageRevealStyle = imageRevealStyle
        restored.tintColor = tintColor
        restored.brushingReminder = reminder
        guard !RestoreComparison.isEqual(live, restored) else { return }
        try Profile.find(legacy.id).update {
            $0.name = legacy.name
            $0.birthday = legacy.birthday
            $0.avatarImageData = legacy.avatarImageData
            $0.selectedAlbumIdentifier = legacy.selectedAlbumIdentifier
            $0.imageRevealStyle = imageRevealStyle
            $0.tintColor = tintColor
            $0.brushingReminder = reminder
        }
        .execute(db)
    }

    /// `isStreakKeeper` is nil for the legacy format, which does not carry it. Then a new event
    /// gets the database default, and an event that is already in the database keeps its value.
    private static func writeEvent(
        id: UUID,
        profileID: UUID,
        timestamp: Date,
        photoLocalIdentifier: String?,
        isStreakKeeper: Bool?,
        live: BrushingEvent?,
        in db: Database
    ) throws {
        guard let live else {
            if let isStreakKeeper {
                try BrushingEvent.insert {
                    ($0.id, $0.profileID, $0.timestamp, $0.photoLocalIdentifier, $0.isStreakKeeper)
                } values: {
                    (id, profileID, ExportV2.storedDate(timestamp), photoLocalIdentifier, isStreakKeeper)
                }
                .execute(db)
            } else {
                try BrushingEvent.insert {
                    ($0.id, $0.profileID, $0.timestamp, $0.photoLocalIdentifier)
                } values: {
                    (id, profileID, timestamp, photoLocalIdentifier)
                }
                .execute(db)
            }
            return
        }
        var restored = live
        restored.profileID = profileID
        restored.timestamp = timestamp
        restored.photoLocalIdentifier = photoLocalIdentifier
        restored.isStreakKeeper = isStreakKeeper ?? live.isStreakKeeper
        guard !RestoreComparison.isEqual(live, restored) else { return }
        let storedTimestamp = isStreakKeeper == nil ? timestamp : ExportV2.storedDate(timestamp)
        try BrushingEvent.find(id).update {
            $0.profileID = profileID
            $0.timestamp = storedTimestamp
            $0.photoLocalIdentifier = photoLocalIdentifier
            $0.isStreakKeeper = restored.isStreakKeeper
        }
        .execute(db)
    }

    private static func writeLedgerEntry(
        _ entry: ExportV2.LedgerEntryRecord,
        profileID: UUID,
        reason: TokenLedgerReason,
        live: TokenLedgerEntry?,
        in db: Database
    ) throws {
        guard let live else {
            try TokenLedgerEntry.insert {
                ($0.id, $0.profileID, $0.amount, $0.reason, $0.timestamp, $0.brushingEventID)
            } values: {
                (entry.id, profileID, entry.amount, reason, ExportV2.storedDate(entry.timestamp), entry.brushingEventID)
            }
            .execute(db)
            return
        }
        var restored = live
        restored.profileID = profileID
        restored.amount = entry.amount
        restored.reason = reason
        restored.timestamp = entry.timestamp
        restored.brushingEventID = entry.brushingEventID
        guard !RestoreComparison.isEqual(live, restored) else { return }
        try TokenLedgerEntry.find(entry.id).update {
            $0.profileID = profileID
            $0.amount = entry.amount
            $0.reason = reason
            $0.timestamp = ExportV2.storedDate(entry.timestamp)
            $0.brushingEventID = entry.brushingEventID
        }
        .execute(db)
    }

    private static func insertProfile(_ profile: ExportV2.ProfileRecord, in db: Database) throws {
        try Profile.insert {
            (
                $0.id, $0.name, $0.birthday, $0.avatarImageData, $0.selectedAlbumIdentifier,
                $0.imageRevealStyle, $0.tintColor,
                $0.brushingReminder.morningEnabled, $0.brushingReminder.morningHour,
                $0.brushingReminder.morningMinute, $0.brushingReminder.eveningEnabled,
                $0.brushingReminder.eveningHour, $0.brushingReminder.eveningMinute,
                $0.lastCelebratedMilestone, $0.celebratedStreakStart
            )
        } values: {
            (
                profile.id, profile.name, ExportV2.storedDate(profile.birthday),
                profile.avatarImageData, profile.selectedAlbumIdentifier,
                ImageRevealStyle(rawValue: profile.imageRevealStyle) ?? .bubbles,
                ProfileColor(rawValue: profile.tintColor) ?? .blue,
                profile.morningEnabled, profile.morningHour, profile.morningMinute,
                profile.eveningEnabled, profile.eveningHour, profile.eveningMinute,
                profile.lastCelebratedMilestone, profile.celebratedStreakStart.map(ExportV2.storedDate)
            )
        }
        .execute(db)
    }

    /// Inserts the profile row only. `replaceAll` writes the events.
    /// The legacy format has no ledger, no Streak Keeper flag, and no milestone record.
    /// Those columns get their database defaults.
    private static func insertLegacy(_ legacy: LegacyProfile, in db: Database) throws {
        let reminder = legacy.brushingReminder
        try Profile.insert {
            (
                $0.id, $0.name, $0.birthday, $0.avatarImageData, $0.selectedAlbumIdentifier,
                $0.imageRevealStyle, $0.tintColor,
                $0.brushingReminder.morningEnabled, $0.brushingReminder.morningHour,
                $0.brushingReminder.morningMinute, $0.brushingReminder.eveningEnabled,
                $0.brushingReminder.eveningHour, $0.brushingReminder.eveningMinute
            )
        } values: {
            (
                legacy.id, legacy.name, legacy.birthday,
                legacy.avatarImageData, legacy.selectedAlbumIdentifier,
                ImageRevealStyle(rawValue: legacy.imageRevealStyle) ?? .bubbles,
                ProfileColor(rawValue: legacy.tintColor) ?? .blue,
                reminder.morningEnabled, reminder.morningHour, reminder.morningMinute,
                reminder.eveningEnabled, reminder.eveningHour, reminder.eveningMinute
            )
        }
        .execute(db)
    }
}
