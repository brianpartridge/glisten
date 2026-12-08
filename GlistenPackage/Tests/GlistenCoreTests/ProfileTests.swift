//
//  ProfileTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct ProfileTests {
    // These events are never stored, so they need no real profile.
    private let profileID = UUID(-1)

    @Test func roundtrip() throws {
        let profile = Profile(id: UUID(-1001), name: "Alice", birthday: Date(timeIntervalSince1970: 1_000_000_000))
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(Profile.self, from: data)
        #expect(decoded.id == profile.id)
        #expect(decoded.name == "Alice")
        #expect(decoded.birthday == profile.birthday)
    }

    @Test func nilOptionals() throws {
        let profile = Profile(id: UUID(-1002), name: "Charlie", birthday: testBirthday)
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(Profile.self, from: data)
        #expect(decoded.avatarImageData == nil)
        #expect(decoded.selectedAlbumIdentifier == nil)
    }

    @Test func brushingEventRoundtrip() throws {
        let event = BrushingEvent(
            id: UUID(-1003),
            profileID: profileID,
            timestamp: Date(timeIntervalSince1970: 500_000),
            photoLocalIdentifier: "ABC123"
        )
        let data = try JSONEncoder().encode(event)
        let decoded = try JSONDecoder().decode(BrushingEvent.self, from: data)
        #expect(decoded.id == event.id)
        #expect(decoded.timestamp == event.timestamp)
        #expect(decoded.photoLocalIdentifier == "ABC123")
    }

    @Test func brushingEventNilPhoto() throws {
        let event = BrushingEvent(id: UUID(-1004), profileID: profileID, timestamp: testNow)
        let data = try JSONEncoder().encode(event)
        let decoded = try JSONDecoder().decode(BrushingEvent.self, from: data)
        #expect(decoded.photoLocalIdentifier == nil)
    }
}
