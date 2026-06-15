//
//  Models.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Foundation

/// Defines how the background image is revealed during brushing
public enum ImageRevealStyle: String, Codable, CaseIterable, Sendable {
    case fade = "Fade"
    case blur = "Blur"
    case pixelate = "Pixelate"
    case zoom = "Zoom"
    case slideUp = "Slide Up"
    case slideDown = "Slide Down"
    case bubbles = "Bubbles"
    case flip = "Flip"

    public var description: String {
        switch self {
        case .fade:
            return "Image fades in gradually"
        case .blur:
            return "Image starts blurred, becomes clear"
        case .pixelate:
            return "Image starts pixelated, becomes sharp"
        case .zoom:
            return "Image starts zoomed in, zooms out"
        case .slideUp:
            return "Image slides up from bottom to reveal"
        case .slideDown:
            return "Image slides down from top to reveal"
        case .bubbles:
            return "Bubbles pop to reveal the image"
        case .flip:
            return "Tiles flip to reveal the image"
        }
    }
}

/// Per-profile notification reminder settings
public struct BrushingReminder: Codable, Equatable, Sendable {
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

/// Represents a single teeth brushing event
public struct BrushingEvent: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var timestamp: Date
    public var photoLocalIdentifier: String?

    public init(id: UUID = UUID(), timestamp: Date = Date(), photoLocalIdentifier: String? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.photoLocalIdentifier = photoLocalIdentifier
    }
}

/// Represents a profile for a child
public struct Profile: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var birthday: Date
    public var avatarImageData: Data?
    public var selectedAlbumIdentifier: String?
    public var imageRevealStyle: ImageRevealStyle
    public var tintColor: ProfileColor
    public var brushingEvents: [BrushingEvent]
    public var brushingReminder: BrushingReminder

    public init(id: UUID = UUID(), name: String, birthday: Date = Date(), avatarImageData: Data? = nil, selectedAlbumIdentifier: String? = nil, imageRevealStyle: ImageRevealStyle = .bubbles, tintColor: ProfileColor = .blue, brushingEvents: [BrushingEvent] = [], brushingReminder: BrushingReminder = .default) {
        self.id = id
        self.name = name
        self.birthday = birthday
        self.avatarImageData = avatarImageData
        self.selectedAlbumIdentifier = selectedAlbumIdentifier
        self.imageRevealStyle = imageRevealStyle
        self.tintColor = tintColor
        self.brushingEvents = brushingEvents
        self.brushingReminder = brushingReminder
    }

    // MARK: - Backward Compatible Decoding

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)

        // birthday: Added in a later version, default to today for existing profiles
        birthday = try container.decodeIfPresent(Date.self, forKey: .birthday) ?? Date()

        avatarImageData = try container.decodeIfPresent(Data.self, forKey: .avatarImageData)
        selectedAlbumIdentifier = try container.decodeIfPresent(String.self, forKey: .selectedAlbumIdentifier)
        imageRevealStyle = try container.decode(ImageRevealStyle.self, forKey: .imageRevealStyle)
        tintColor = try container.decode(ProfileColor.self, forKey: .tintColor)
        brushingEvents = try container.decode([BrushingEvent].self, forKey: .brushingEvents)

        // brushingReminder: Added in a later version, default to disabled for existing profiles
        brushingReminder = try container.decodeIfPresent(BrushingReminder.self, forKey: .brushingReminder) ?? .default
    }
}
