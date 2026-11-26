//
//  ExportFormat.swift
//  Glisten
//

import Foundation
import SQLiteData

// MARK: - Format detection

/// The contents of an export file, in one of the formats that Glisten can import.
///
/// - Version 1 (legacy): a bare JSON array of `LegacyProfile`. It has profiles and events only.
/// - Version 2: a JSON object with `formatVersion: 2`. See `ExportV2`.
/// - Version 3: a JSON object with `formatVersion: 3`. See `ExportV3`. The export writes it.
enum ExportFile {
    case legacy([LegacyProfile])
    case v2(ExportV2.File)
    case v3(ExportV3.File)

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
            switch header.formatVersion {
            case ExportV2.formatVersion:
                return .v2(try ExportV2.decoder().decode(ExportV2.File.self, from: data))
            case ExportV3.formatVersion:
                return .v3(try ExportV2.decoder().decode(ExportV3.File.self, from: data))
            default:
                throw FormatError.unsupportedVersion(header.formatVersion)
            }
        default:
            throw FormatError.notAnExportFile
        }
    }

    /// The number of profiles in the file. The import confirmation shows it.
    var profileCount: Int {
        switch self {
        case .legacy(let profiles): profiles.count
        case .v2(let file): file.profiles.count
        case .v3(let file): file.profiles.count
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
    static func validateLedger(_ file: ExportV3.File) throws {
        for profile in file.profiles {
            var sum = 0
            for entry in profile.tokenLedgerEntries {
                guard entry.amount.magnitude <= UInt(maximumLedgerAmount) else {
                    throw ExportImportError.ledgerAmountOutOfRange(entry.amount)
                }
                let (next, overflow) = sum.addingReportingOverflow(entry.amount)
                guard !overflow else {
                    throw ExportImportError.ledgerBalanceOutOfRange(profile.id)
                }
                sum = next
            }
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

// MARK: - Version 3

/// Export format version 3. It is version 2 with the generated image settings of each profile
/// and the saved generated image of each event. These types are frozen: do not change their
/// fields or coding keys. For a new field, add a version 4.
///
/// It uses the encoder, decoder, and date rules of `ExportV2`.
enum ExportV3 {
    static let formatVersion = 3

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
        var usesGeneratedImages: Bool
        var generatedImageStyle: String
        var brushingEvents: [EventRecord]
        var tokenLedgerEntries: [LedgerEntryRecord]
    }

    struct EventRecord: Codable, Equatable {
        var id: UUID
        var timestamp: Date
        var photoLocalIdentifier: String?
        var isStreakKeeper: Bool
        var generatedPhotoLocalIdentifier: String?
    }

    struct LedgerEntryRecord: Codable, Equatable {
        var id: UUID
        var amount: Int
        var reason: String
        var timestamp: Date
        var brushingEventID: UUID?
    }
}

extension ExportV3.File {
    /// A version 3 file with the data of a version 2 file. The new fields get the database
    /// defaults: no generated images, the Animation style, and no saved generated image.
    init(_ file: ExportV2.File) {
        self.init(
            formatVersion: ExportV3.formatVersion,
            profiles: file.profiles.map { profile in
                ExportV3.ProfileRecord(
                    id: profile.id,
                    name: profile.name,
                    birthday: profile.birthday,
                    avatarImageData: profile.avatarImageData,
                    selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
                    imageRevealStyle: profile.imageRevealStyle,
                    tintColor: profile.tintColor,
                    morningEnabled: profile.morningEnabled,
                    morningHour: profile.morningHour,
                    morningMinute: profile.morningMinute,
                    eveningEnabled: profile.eveningEnabled,
                    eveningHour: profile.eveningHour,
                    eveningMinute: profile.eveningMinute,
                    lastCelebratedMilestone: profile.lastCelebratedMilestone,
                    celebratedStreakStart: profile.celebratedStreakStart,
                    usesGeneratedImages: false,
                    generatedImageStyle: GeneratedImageStyle.animation.rawValue,
                    brushingEvents: profile.brushingEvents.map {
                        ExportV3.EventRecord(
                            id: $0.id,
                            timestamp: $0.timestamp,
                            photoLocalIdentifier: $0.photoLocalIdentifier,
                            isStreakKeeper: $0.isStreakKeeper,
                            generatedPhotoLocalIdentifier: nil
                        )
                    },
                    tokenLedgerEntries: profile.tokenLedgerEntries.map {
                        ExportV3.LedgerEntryRecord(
                            id: $0.id,
                            amount: $0.amount,
                            reason: $0.reason,
                            timestamp: $0.timestamp,
                            brushingEventID: $0.brushingEventID
                        )
                    }
                )
            }
        )
    }
}

// MARK: - Database

enum ExportImportError: Error, LocalizedError, Equatable {
    case unknownLedgerReason(String)
    case ledgerAmountOutOfRange(Int)
    case ledgerBalanceOutOfRange(UUID)

    var errorDescription: String? {
        switch self {
        case .unknownLedgerReason(let reason):
            "The file has an unknown token entry type: \(reason)."
        case .ledgerAmountOutOfRange(let amount):
            "The file has a token amount that is not valid: \(amount)."
        case .ledgerBalanceOutOfRange(let profileID):
            "The file has a token balance that is too large for profile \(profileID)."
        }
    }
}

extension ExportV3.File {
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
            formatVersion: ExportV3.formatVersion,
            profiles: profiles.map { profile in
                ExportV3.ProfileRecord(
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
                    usesGeneratedImages: profile.usesGeneratedImages,
                    generatedImageStyle: profile.generatedImageStyle.rawValue,
                    brushingEvents: (events[profile.id] ?? []).map {
                        ExportV3.EventRecord(
                            id: $0.id,
                            timestamp: $0.timestamp,
                            photoLocalIdentifier: $0.photoLocalIdentifier,
                            isStreakKeeper: $0.isStreakKeeper,
                            generatedPhotoLocalIdentifier: $0.generatedPhotoLocalIdentifier
                        )
                    },
                    tokenLedgerEntries: (entries[profile.id] ?? []).map {
                        ExportV3.LedgerEntryRecord(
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
    /// Deletes all profiles, with their events and ledger entries, then inserts the file.
    ///
    /// Call it inside one write transaction, so an error leaves the database unchanged.
    /// Each insert names its columns, so each column comes from a field of the frozen format.
    /// A column that the format does not have gets its database default.
    func replaceAll(in db: Database) throws {
        let file: ExportV3.File
        switch self {
        case .legacy(let profiles):
            try Profile.delete().execute(db)
            for profile in profiles {
                try Self.insertLegacy(profile, in: db)
            }
            return
        case .v2(let version2):
            file = ExportV3.File(version2)
        case .v3(let version3):
            file = version3
        }
        try ExportV2.validateLedger(file)
        try Profile.delete().execute(db)
        for profile in file.profiles {
            try Self.insertProfile(profile, in: db)
        }
        // Insert all events before the ledger, because a ledger entry can link to an event.
        for profile in file.profiles {
            for event in profile.brushingEvents {
                try BrushingEvent.insert {
                    (
                        $0.id, $0.profileID, $0.timestamp, $0.photoLocalIdentifier, $0.isStreakKeeper,
                        $0.generatedPhotoLocalIdentifier
                    )
                } values: {
                    (
                        event.id,
                        profile.id,
                        ExportV2.storedDate(event.timestamp),
                        event.photoLocalIdentifier,
                        event.isStreakKeeper,
                        event.generatedPhotoLocalIdentifier
                    )
                }
                .execute(db)
            }
        }
        for profile in file.profiles {
            for entry in profile.tokenLedgerEntries {
                guard let reason = TokenLedgerReason(rawValue: entry.reason) else {
                    throw ExportImportError.unknownLedgerReason(entry.reason)
                }
                try TokenLedgerEntry.insert {
                    ($0.id, $0.profileID, $0.amount, $0.reason, $0.timestamp, $0.brushingEventID)
                } values: {
                    (
                        entry.id,
                        profile.id,
                        entry.amount,
                        reason,
                        ExportV2.storedDate(entry.timestamp),
                        entry.brushingEventID
                    )
                }
                .execute(db)
            }
        }
    }

    private static func insertProfile(_ profile: ExportV3.ProfileRecord, in db: Database) throws {
        try Profile.insert {
            (
                $0.id, $0.name, $0.birthday, $0.avatarImageData, $0.selectedAlbumIdentifier,
                $0.imageRevealStyle, $0.tintColor,
                $0.brushingReminder.morningEnabled, $0.brushingReminder.morningHour,
                $0.brushingReminder.morningMinute, $0.brushingReminder.eveningEnabled,
                $0.brushingReminder.eveningHour, $0.brushingReminder.eveningMinute,
                $0.lastCelebratedMilestone, $0.celebratedStreakStart,
                $0.usesGeneratedImages, $0.generatedImageStyle
            )
        } values: {
            (
                profile.id, profile.name, ExportV2.storedDate(profile.birthday),
                profile.avatarImageData, profile.selectedAlbumIdentifier,
                ImageRevealStyle(rawValue: profile.imageRevealStyle) ?? .bubbles,
                ProfileColor(rawValue: profile.tintColor) ?? .blue,
                profile.morningEnabled, profile.morningHour, profile.morningMinute,
                profile.eveningEnabled, profile.eveningHour, profile.eveningMinute,
                profile.lastCelebratedMilestone, profile.celebratedStreakStart.map(ExportV2.storedDate),
                profile.usesGeneratedImages,
                GeneratedImageStyle(rawValue: profile.generatedImageStyle) ?? .animation
            )
        }
        .execute(db)
    }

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

        for event in legacy.brushingEvents {
            try BrushingEvent.insert {
                ($0.id, $0.profileID, $0.timestamp, $0.photoLocalIdentifier)
            } values: {
                (event.id, legacy.id, event.timestamp, event.photoLocalIdentifier)
            }
            .execute(db)
        }
    }
}
