//
//  Models.swift
//  Brushing
//
//  Created by Brian Partridge on 11/5/25.
//

import Foundation
import SwiftUI

/// Represents a single teeth brushing event
struct BrushingEvent: Codable, Identifiable {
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
struct Profile: Codable, Identifiable {
    let id: UUID
    var name: String
    var avatarImageData: Data?
    var selectedAlbumIdentifier: String?
    var brushingEvents: [BrushingEvent]
    
    init(id: UUID = UUID(), name: String, avatarImageData: Data? = nil, selectedAlbumIdentifier: String? = nil, brushingEvents: [BrushingEvent] = []) {
        self.id = id
        self.name = name
        self.avatarImageData = avatarImageData
        self.selectedAlbumIdentifier = selectedAlbumIdentifier
        self.brushingEvents = brushingEvents
    }
    
    // Helper to get UIImage from data
    var avatarImage: UIImage? {
        guard let data = avatarImageData else { return nil }
        return UIImage(data: data)
    }
}

