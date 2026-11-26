//
//  Models.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Foundation
import StructuredQueries

/// Defines how the background image is revealed during brushing
public enum ImageRevealStyle: String, Codable, CaseIterable, Sendable, QueryBindable {
    case fade = "Fade"
    case blur = "Blur"
    case pixelate = "Pixelate"
    case zoom = "Zoom"
    case slideUp = "Slide Up"
    case slideDown = "Slide Down"
    case bubbles = "Bubbles"
    case flip = "Flip"
    case slidingTiles = "Sliding Tiles"
    case puzzlePieces = "Puzzle Pieces"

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
        }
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
    /// The album photo of the brush. For a generated image, the seed photo. The photo choice
    /// rules use it.
    public var photoLocalIdentifier: String?
    public var isStreakKeeper: Bool
    /// The generated image that the brush revealed, after the app saved it to the photo library.
    public var generatedPhotoLocalIdentifier: String?

    public init(
        id: UUID = UUID(),
        profileID: UUID = UUID(),
        timestamp: Date,
        photoLocalIdentifier: String? = nil,
        isStreakKeeper: Bool = false,
        generatedPhotoLocalIdentifier: String? = nil
    ) {
        self.id = id
        self.profileID = profileID
        self.timestamp = timestamp
        self.photoLocalIdentifier = photoLocalIdentifier
        self.isStreakKeeper = isStreakKeeper
        self.generatedPhotoLocalIdentifier = generatedPhotoLocalIdentifier
    }

    /// The image that the brush revealed: the saved generated image, or else the album photo.
    /// Views that show the photo of a brush use it.
    public var displayPhotoLocalIdentifier: String? {
        generatedPhotoLocalIdentifier ?? photoLocalIdentifier
    }
}

public enum RewardError: Error, Equatable {
    case insufficientTokens
    case streakKeeperNotEligible
}

public enum TokenLedgerReason: String, Codable, CaseIterable, Sendable, QueryBindable {
    case brushSession
    case dailyGoalBonus
    case streakBonus
    case streakKeeperRedemption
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
        id: UUID = UUID(),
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
    /// `ProfileManager.updateProfile` keeps both values; write them with
    /// `ProfileManager.setMilestoneRecord(_:for:)`.
    public var lastCelebratedMilestone: Int
    /// The first day of the streak that celebrated `lastCelebratedMilestone`.
    public var celebratedStreakStart: Date?
    /// Experimental. When true, each brush reveals a new image that the device generates from a
    /// random album photo, in place of the photo. See `BrushingActivityViewModel.loadPhoto()`.
    public var usesGeneratedImages: Bool
    /// The look of the generated images. It has an effect only when `usesGeneratedImages` is true.
    public var generatedImageStyle: GeneratedImageStyle

    public init(
        id: UUID = UUID(),
        name: String,
        birthday: Date,
        avatarImageData: Data? = nil,
        selectedAlbumIdentifier: String? = nil,
        imageRevealStyle: ImageRevealStyle = .bubbles,
        tintColor: ProfileColor = .blue,
        brushingReminder: BrushingReminder = .default,
        lastCelebratedMilestone: Int = 0,
        celebratedStreakStart: Date? = nil,
        usesGeneratedImages: Bool = false,
        generatedImageStyle: GeneratedImageStyle = .animation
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
        self.usesGeneratedImages = usesGeneratedImages
        self.generatedImageStyle = generatedImageStyle
    }
}
