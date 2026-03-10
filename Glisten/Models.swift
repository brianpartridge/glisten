//
//  Models.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import Foundation
import SwiftUI

/// Defines how the background image is revealed during brushing
enum ImageRevealStyle: String, Codable, CaseIterable {
    case fade = "Fade"
    case blur = "Blur"
    case pixelate = "Pixelate"
    case zoom = "Zoom"
    case slideUp = "Slide Up"
    case slideDown = "Slide Down"
    case bubbles = "Bubbles"
    case flip = "Flip"
    
    var description: String {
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

/// Represents a single teeth brushing event
struct BrushingEvent: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let timestamp: Date
    let photoLocalIdentifier: String?
    
    init(id: UUID = UUID(), timestamp: Date = Date(), photoLocalIdentifier: String? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.photoLocalIdentifier = photoLocalIdentifier
    }
}

/// Represents a profile for a child
struct Profile: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var birthday: Date
    var avatarImageData: Data?
    var selectedAlbumIdentifier: String?
    var imageRevealStyle: ImageRevealStyle
    var tintColor: ProfileColor
    var brushingEvents: [BrushingEvent]
    
    init(id: UUID = UUID(), name: String, birthday: Date = Date(), avatarImageData: Data? = nil, selectedAlbumIdentifier: String? = nil, imageRevealStyle: ImageRevealStyle = .bubbles, tintColor: ProfileColor = .blue, brushingEvents: [BrushingEvent] = []) {
        self.id = id
        self.name = name
        self.birthday = birthday
        self.avatarImageData = avatarImageData
        self.selectedAlbumIdentifier = selectedAlbumIdentifier
        self.imageRevealStyle = imageRevealStyle
        self.tintColor = tintColor
        self.brushingEvents = brushingEvents
    }
    
    // MARK: - Backward Compatible Decoding
    
    init(from decoder: Decoder) throws {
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
    }
    
    // Helper to get UIImage from data
    var avatarImage: UIImage? {
        guard let data = avatarImageData else { return nil }
        return UIImage(data: data)
    }
}

