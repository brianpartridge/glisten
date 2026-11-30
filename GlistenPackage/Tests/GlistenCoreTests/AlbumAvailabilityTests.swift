//
//  AlbumAvailabilityTests.swift
//  GlistenCoreTests
//
//  An album identifier from another device can name no album here. The app asks for an album
//  on this device and never clears the identifier.
//

import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

@MainActor
@Suite(.dependencies {
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct AlbumAvailabilityTests {
    private let emmaID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    private let albumID = "album-from-other-iphone"

    private func makeDetail(_ availability: AlbumAvailability) -> (ProfileManager, ProfileDetailViewModel) {
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday, selectedAlbumIdentifier: albumID))
        let photos = FakePhotoService(albumAvailabilities: [albumID: availability])
        let model = ProfileDetailViewModel(
            profileManager: manager,
            profileId: emmaID,
            photoService: photos,
            albumTitleProvider: { photos.getAlbumTitle(for: $0) }
        )
        return (manager, model)
    }

    // MARK: - Detail

    @Test
    func missingAlbumShowsAMessageThatOpensTheParentalGate() throws {
        let (manager, model) = makeDetail(.notFound)

        let message = try #require(model.state.statusMessages.first { $0.id == "albumNotFound" })
        #expect(message.text == "Choose Emma's album on this iPhone")
        #expect(message.action == .chooseAlbum)

        model.statusMessageTapped(message)

        #expect(model.state.activeSheet == .parentalGate)
        #expect(manager.getProfile(by: emmaID)?.selectedAlbumIdentifier == albumID)
    }

    @Test(arguments: [AlbumAvailability.available, .noAccess])
    func noMessageWhenTheAlbumIsHereOrCannotBeChecked(_ availability: AlbumAvailability) {
        let (_, model) = makeDetail(availability)

        #expect(!model.state.statusMessages.contains { $0.id == "albumNotFound" })
    }

    @Test
    func noMessageWhenTheProfileHasNoAlbum() {
        let manager = ProfileManager()
        manager.addProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = ProfileDetailViewModel(profileManager: manager, profileId: emmaID, photoService: FakePhotoService())

        #expect(model.state.statusMessages.isEmpty)
    }

    // MARK: - Edit

    @Test
    func editScreenSaysTheAlbumIsNotFoundAndKeepsTheIdentifier() throws {
        let (manager, model) = makeDetail(.notFound)
        model.editButtonTapped()
        let edit = try #require(model.editProfileViewModel)

        #expect(edit.state.albumNotOnThisDevice)
        #expect(edit.state.selectedAlbumTitle == nil)
        #expect(edit.state.selectedAlbumIdentifier == albumID)

        edit.state.name = "Emma B"
        edit.saveButtonTapped()

        #expect(manager.getProfile(by: emmaID)?.selectedAlbumIdentifier == albumID)
    }

    @Test
    func editScreenWithNoPhotoAccessDoesNotSayNotFound() throws {
        let (_, model) = makeDetail(.noAccess)
        model.editButtonTapped()
        let edit = try #require(model.editProfileViewModel)

        #expect(!edit.state.albumNotOnThisDevice)
    }

    @Test
    func choosingAnAlbumClearsTheWarning() throws {
        let (manager, model) = makeDetail(.notFound)
        model.editButtonTapped()
        let edit = try #require(model.editProfileViewModel)

        edit.albumSelected(identifier: "album-here", title: "Brushing")
        #expect(!edit.state.albumNotOnThisDevice)
        edit.saveButtonTapped()

        #expect(manager.getProfile(by: emmaID)?.selectedAlbumIdentifier == "album-here")
    }
}
