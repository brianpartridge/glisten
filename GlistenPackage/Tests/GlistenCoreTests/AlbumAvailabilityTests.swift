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
    $0.uuid = .incrementing
    $0.date.now = testNow
    $0.calendar = testCalendar
    try $0.bootstrapDatabase()
})
struct AlbumAvailabilityTests {
    private let emmaID = UUID(-1)
    private let albumID = "album-from-other-iphone"

    private func makeDetail(_ availability: AlbumAvailability) -> ProfileDetailViewModel {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday, selectedAlbumIdentifier: albumID))
        let photos = FakePhotoService(albumAvailabilities: [albumID: availability])
        let model = ProfileDetailViewModel(
            profileId: emmaID,
            photoService: photos,
            albumTitleProvider: { photos.getAlbumTitle(for: $0) }
        )
        return model
    }

    // MARK: - Detail

    @Test
    func missingAlbumShowsAMessageThatOpensTheParentalGate() async throws {
        let model = makeDetail(.notFound)
        #expect(!model.state.statusMessages.contains { $0.id == "albumNotFound" })
        await model.albumCheckNeeded()

        let message = try #require(model.state.statusMessages.first { $0.id == "albumNotFound" })
        #expect(message.text == "Choose Emma's album on this iPhone")
        #expect(message.action == .chooseAlbum)

        model.statusMessageTapped(message)

        #expect(model.state.activeSheet == .parentalGate)
        #expect(storedProfile(emmaID)?.selectedAlbumIdentifier == albumID)
    }

    @Test(arguments: [AlbumAvailability.available, .noAccess])
    func noMessageWhenTheAlbumIsHereOrCannotBeChecked(_ availability: AlbumAvailability) async {
        let model = makeDetail(availability)
        await model.albumCheckNeeded()

        #expect(!model.state.statusMessages.contains { $0.id == "albumNotFound" })
    }

    @Test
    func noMessageWhenTheProfileHasNoAlbum() async {
        insertProfile(Profile(id: emmaID, name: "Emma", birthday: testBirthday))
        let model = ProfileDetailViewModel(profileId: emmaID, photoService: FakePhotoService())
        await model.albumCheckNeeded()

        #expect(model.state.statusMessages.isEmpty)
    }

    // MARK: - Edit

    @Test
    func editScreenSaysTheAlbumIsNotFoundAndKeepsTheIdentifier() async throws {
        let model = makeDetail(.notFound)
        model.editButtonTapped()
        let edit = try #require(model.editProfileViewModel)

        #expect(edit.state.albumNotOnThisDevice)
        #expect(edit.state.selectedAlbumTitle == nil)
        #expect(edit.state.selectedAlbumIdentifier == albumID)

        edit.state.name = "Emma B"
        await edit.saveButtonTapped()

        #expect(storedProfile(emmaID)?.selectedAlbumIdentifier == albumID)
    }

    @Test
    func editScreenWithNoPhotoAccessDoesNotSayNotFound() throws {
        let model = makeDetail(.noAccess)
        model.editButtonTapped()
        let edit = try #require(model.editProfileViewModel)

        #expect(!edit.state.albumNotOnThisDevice)
    }

    @Test
    func choosingAnAlbumClearsTheWarning() async throws {
        let model = makeDetail(.notFound)
        model.editButtonTapped()
        let edit = try #require(model.editProfileViewModel)

        edit.albumSelected(identifier: "album-here", title: "Brushing")
        #expect(!edit.state.albumNotOnThisDevice)
        await edit.saveButtonTapped()

        #expect(storedProfile(emmaID)?.selectedAlbumIdentifier == "album-here")
    }
}
