//
//  Models.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Foundation
import StructuredQueries

/// Defines how the background image is revealed during brushing.
///
/// The text is stored in `profiles.imageRevealStyle`. See `StoredEnum` for an unknown value.
public enum ImageRevealStyle: StoredEnum, Codable, QueryBindable {
    case fade
    case blur
    case pixelate
    case zoom
    case slideUp
    case slideDown
    case bubbles
    case flip
    case slidingTiles
    case puzzlePieces
    /// A style of a newer app version. Only `init(rawValue:)` makes it.
    case unknown(String)

    public static let allCases: [ImageRevealStyle] = [
        .fade, .blur, .pixelate, .zoom, .slideUp, .slideDown, .bubbles, .flip, .slidingTiles, .puzzlePieces
    ]

    /// The style that the app shows for an unknown value, and the style of a new profile.
    public static let fallback: ImageRevealStyle = .bubbles

    /// The stored text. Do not change the text of a known case.
    public var rawValue: String {
        switch self {
        case .fade: "Fade"
        case .blur: "Blur"
        case .pixelate: "Pixelate"
        case .zoom: "Zoom"
        case .slideUp: "Slide Up"
        case .slideDown: "Slide Down"
        case .bubbles: "Bubbles"
        case .flip: "Flip"
        case .slidingTiles: "Sliding Tiles"
        case .puzzlePieces: "Puzzle Pieces"
        case .unknown(let text): text
        }
    }

    /// `self` when known, otherwise `fallback`. Use it only to show the style, never for a write.
    public var resolved: ImageRevealStyle {
        isKnown ? self : Self.fallback
    }

    public var description: String {
        switch self {
        case .fade: return "Image fades in gradually"
        case .blur: return "Image starts blurred, becomes clear"
        case .pixelate: return "Image starts pixelated, becomes sharp"
        case .zoom: return "Image starts zoomed in, zooms out"
        case .slideUp: return "Image slides up from bottom to reveal"
        case .slideDown: return "Image slides down from top to reveal"
        case .bubbles: return "Bubbles pop to reveal the image"
        case .flip: return "Tiles flip to reveal the image"
        case .slidingTiles: return "A sliding tile puzzle solves itself"
        case .puzzlePieces: return "Puzzle pieces fly up into place"
        case .unknown: return "A style from a newer version of Glisten"
        }
    }

    /// Decodes a NULL column as `fallback`, the style of a new profile.
    ///
    /// The `profiles` column allows NULL, and iCloud sync writes NULL for a record that lacks
    /// the field. One such row must not make each read of the profiles fail (issue #91). An
    /// unknown text gives `.unknown(text)` (issue #118).
    public init(decoder: inout some QueryDecoder) throws {
        guard let rawValue = try decoder.decode(String.self) else {
            self = Self.fallback
            return
        }
        self.init(rawValue: rawValue)
    }
}

/// Per-profile notification reminder settings — stored as grouped columns in the profiles table
@Selection public struct BrushingReminder: Codable, Equatable, Sendable {
    public var morningEnabled: Bool
    public var morningHour: Int
    public var morningMinute: Int
    public var eveningEnabled: Bool
    public var eveningHour: Int
    public var eveningMinute: Int

    public init(
        morningEnabled: Bool,
        morningHour: Int,
        morningMinute: Int,
        eveningEnabled: Bool,
        eveningHour: Int,
        eveningMinute: Int
    ) {
        self.morningEnabled = morningEnabled
        self.morningHour = morningHour
        self.morningMinute = morningMinute
        self.eveningEnabled = eveningEnabled
        self.eveningHour = eveningHour
        self.eveningMinute = eveningMinute
    }

    public static let `default` = BrushingReminder(
        morningEnabled: false,
        morningHour: 7,
        morningMinute: 0,
        eveningEnabled: false,
        eveningHour: 19,
        eveningMinute: 0
    )
}

/// A single teeth-brushing session. Stored in the brushingEvents table with a FK to profiles.
@Table public struct BrushingEvent: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var profileID: UUID
    public var timestamp: Date
    public var photoLocalIdentifier: String?
    public var isStreakKeeper: Bool
    /// The Photos cloud identifier (`PHCloudIdentifier.archivalStringValue`) of the photo. It is
    /// the same text on each device, but `photoLocalIdentifier` is local to the device that
    /// brushed. `nil` when the mapping failed or the event has no photo. Issue #96.
    public var photoCloudIdentifier: String?

    public init(
        id: UUID,
        profileID: UUID,
        timestamp: Date,
        photoLocalIdentifier: String? = nil,
        isStreakKeeper: Bool = false,
        photoCloudIdentifier: String? = nil
    ) {
        self.id = id
        self.profileID = profileID
        self.timestamp = timestamp
        self.photoLocalIdentifier = photoLocalIdentifier
        self.isStreakKeeper = isStreakKeeper
        self.photoCloudIdentifier = photoCloudIdentifier
    }
}

/// One album choice of a profile. Stored in the profileAlbumSelections table with a FK to
/// profiles. Issue #96.
///
/// A profile can have one entry for each device or Photos library. A device uses the newest
/// entry that resolves on it. A save removes each entry that resolves on this device, then adds
/// the new entry. So two devices with iCloud Photos off, or two parents of a shared brusher, can
/// each keep their own album. Keep this type free of any account or device column (#12).
@Table("profileAlbumSelections")
public struct ProfileAlbumSelection: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var profileID: UUID
    /// The local identifier of the album on the device that chose it.
    public var localIdentifier: String
    /// The Photos cloud identifier (`PHCloudIdentifier.archivalStringValue`) of the album. `nil`
    /// when the mapping failed, and for a smart album, which has no shared cloud identifier.
    public var cloudIdentifier: String?
    /// The `PHAssetCollectionSubtype` raw value of a smart album, for example Favorites. A smart
    /// album is found by its subtype on each device. `nil` for other albums.
    public var smartAlbumSubtype: Int?
    /// When the entry was saved. When more than one entry resolves on a device, the newest wins.
    /// Nullable, as each column added for sync.
    public var createdAt: Date?

    public init(
        id: UUID,
        profileID: UUID,
        localIdentifier: String,
        cloudIdentifier: String? = nil,
        smartAlbumSubtype: Int? = nil,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.profileID = profileID
        self.localIdentifier = localIdentifier
        self.cloudIdentifier = cloudIdentifier
        self.smartAlbumSubtype = smartAlbumSubtype
        self.createdAt = createdAt
    }
}

public enum RewardError: Error, Equatable {
    case insufficientTokens
    case streakKeeperNotEligible
}

/// Why a ledger entry credits or debits tokens. The text is stored in
/// `tokenLedgerEntries.reason`. See `StoredEnum` for an unknown value. Nothing shows a reason,
/// and the balance counts the amount of each entry, also an entry with an unknown reason.
public enum TokenLedgerReason: StoredEnum, Codable, QueryBindable {
    /// One token for each completed brush. An event added by hand in the history earns none.
    case brushSession
    /// One token for the brush that reaches the daily goal.
    case dailyGoalBonus
    /// One token for the brush that reaches the daily goal while the current streak is 2 days
    /// or more.
    case streakBonus
    /// The debit of a Streak Keeper purchase. It links to the first synthetic event.
    case streakKeeperRedemption
    /// A reason of a newer app version. Only `init(rawValue:)` makes it.
    case unknown(String)

    public static let allCases: [TokenLedgerReason] = [
        .brushSession, .dailyGoalBonus, .streakBonus, .streakKeeperRedemption
    ]

    /// The stored text. Do not change the text of a known case.
    public var rawValue: String {
        switch self {
        case .brushSession: "brushSession"
        case .dailyGoalBonus: "dailyGoalBonus"
        case .streakBonus: "streakBonus"
        case .streakKeeperRedemption: "streakKeeperRedemption"
        case .unknown(let text): text
        }
    }
}

/// A credit or debit in the token ledger. Balance = SUM(amount) for a profile.
@Table("tokenLedgerEntries") public struct TokenLedgerEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var profileID: UUID
    public var amount: Int
    public var reason: TokenLedgerReason
    public var timestamp: Date
    public var brushingEventID: UUID?

    public init(
        id: UUID,
        profileID: UUID,
        amount: Int,
        reason: TokenLedgerReason,
        timestamp: Date,
        brushingEventID: UUID? = nil
    ) {
        self.id = id
        self.profileID = profileID
        self.amount = amount
        self.reason = reason
        self.timestamp = timestamp
        self.brushingEventID = brushingEventID
    }
}

/// A child's profile. Stored in the profiles table; events live in the brushingEvents table.
@Table public struct Profile: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var birthday: Date
    public var avatarImageData: Data?
    public var selectedAlbumIdentifier: String?
    public var imageRevealStyle: ImageRevealStyle
    public var tintColor: ProfileColor
    public var brushingReminder: BrushingReminder
    /// The largest celebrated streak milestone. 0 means none. It counts only for the streak that
    /// starts on `celebratedStreakStart`. See `StreakMilestoneCalculations`.
    /// `ProfileWrites.update` keeps both values; read and write them with
    /// `StreakMilestoneWrites`.
    public var lastCelebratedMilestone: Int
    /// The first day of the streak that celebrated `lastCelebratedMilestone`.
    public var celebratedStreakStart: Date?

    public init(
        id: UUID,
        name: String,
        birthday: Date,
        avatarImageData: Data? = nil,
        selectedAlbumIdentifier: String? = nil,
        imageRevealStyle: ImageRevealStyle = .bubbles,
        tintColor: ProfileColor = .blue,
        brushingReminder: BrushingReminder = .default,
        lastCelebratedMilestone: Int = 0,
        celebratedStreakStart: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.birthday = birthday
        self.avatarImageData = avatarImageData
        self.selectedAlbumIdentifier = selectedAlbumIdentifier
        self.imageRevealStyle = imageRevealStyle
        self.tintColor = tintColor
        self.brushingReminder = brushingReminder
        self.lastCelebratedMilestone = lastCelebratedMilestone
        self.celebratedStreakStart = celebratedStreakStart
    }
}

// MARK: - Drafts

// A new row is inserted as a draft with no id. The `uuid()` default of the id column gives the
// id, and the insert returns the row. Each draft init has the defaults of the model init.

extension BrushingEvent.Draft {
    public init(
        profileID: UUID,
        timestamp: Date,
        photoLocalIdentifier: String? = nil,
        isStreakKeeper: Bool = false,
        photoCloudIdentifier: String? = nil
    ) {
        self.init(
            id: nil,
            profileID: profileID,
            timestamp: timestamp,
            photoLocalIdentifier: photoLocalIdentifier,
            isStreakKeeper: isStreakKeeper,
            photoCloudIdentifier: photoCloudIdentifier
        )
    }
}

extension ProfileAlbumSelection.Draft {
    public init(
        profileID: UUID,
        localIdentifier: String,
        cloudIdentifier: String? = nil,
        smartAlbumSubtype: Int? = nil,
        createdAt: Date? = nil
    ) {
        self.init(
            id: nil,
            profileID: profileID,
            localIdentifier: localIdentifier,
            cloudIdentifier: cloudIdentifier,
            smartAlbumSubtype: smartAlbumSubtype,
            createdAt: createdAt
        )
    }
}

extension TokenLedgerEntry.Draft {
    public init(
        profileID: UUID,
        amount: Int,
        reason: TokenLedgerReason,
        timestamp: Date,
        brushingEventID: UUID? = nil
    ) {
        self.init(
            id: nil,
            profileID: profileID,
            amount: amount,
            reason: reason,
            timestamp: timestamp,
            brushingEventID: brushingEventID
        )
    }
}

extension Profile.Draft {
    public init(
        name: String,
        birthday: Date,
        avatarImageData: Data? = nil,
        selectedAlbumIdentifier: String? = nil,
        imageRevealStyle: ImageRevealStyle = .bubbles,
        tintColor: ProfileColor = .blue,
        brushingReminder: BrushingReminder = .default,
        lastCelebratedMilestone: Int = 0,
        celebratedStreakStart: Date? = nil
    ) {
        self.init(
            id: nil,
            name: name,
            birthday: birthday,
            avatarImageData: avatarImageData,
            selectedAlbumIdentifier: selectedAlbumIdentifier,
            imageRevealStyle: imageRevealStyle,
            tintColor: tintColor,
            brushingReminder: brushingReminder,
            lastCelebratedMilestone: lastCelebratedMilestone,
            celebratedStreakStart: celebratedStreakStart
        )
    }
}

extension BrushingEvent.Draft: Equatable, Sendable {}
extension ProfileAlbumSelection.Draft: Equatable, Sendable {}
extension TokenLedgerEntry.Draft: Equatable, Sendable {}
extension Profile.Draft: Equatable, Sendable {}
