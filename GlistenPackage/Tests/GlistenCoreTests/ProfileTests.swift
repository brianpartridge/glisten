//
//  ProfileTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct ProfileTests {

    @Test func roundtrip() throws {
        let profile = Profile(name: "Alice", birthday: Date(timeIntervalSince1970: 1_000_000_000))
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(Profile.self, from: data)
        #expect(decoded.id == profile.id)
        #expect(decoded.name == "Alice")
        #expect(decoded.birthday == profile.birthday)
    }

    @Test func backwardCompatMissingBirthday() throws {
        // Simulate old JSON without the birthday key
        let json: [String: Any] = [
            "id": UUID().uuidString,
            "name": "Bob",
            "imageRevealStyle": "Fade",
            "tintColor": "Blue",
            "brushingEvents": []
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(Profile.self, from: data)
        #expect(decoded.name == "Bob")
        // birthday should default to a valid date (not crash)
        #expect(decoded.birthday != Date.distantPast)
    }

    @Test func nilOptionals() throws {
        let profile = Profile(name: "Charlie")
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(Profile.self, from: data)
        #expect(decoded.avatarImageData == nil)
        #expect(decoded.selectedAlbumIdentifier == nil)
    }

    @Test func brushingEventRoundtrip() throws {
        let event = BrushingEvent(timestamp: Date(timeIntervalSince1970: 500_000), photoLocalIdentifier: "ABC123")
        let data = try JSONEncoder().encode(event)
        let decoded = try JSONDecoder().decode(BrushingEvent.self, from: data)
        #expect(decoded.id == event.id)
        #expect(decoded.timestamp == event.timestamp)
        #expect(decoded.photoLocalIdentifier == "ABC123")
    }

    @Test func brushingEventNilPhoto() throws {
        let event = BrushingEvent()
        let data = try JSONEncoder().encode(event)
        let decoded = try JSONDecoder().decode(BrushingEvent.self, from: data)
        #expect(decoded.photoLocalIdentifier == nil)
    }
}
