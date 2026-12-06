//
//  ProfileDetailViewModel+Photos.swift
//  Glisten
//

import Foundation

// The photo and album actions of the profile screen (issue #96). They are in this file, because
// `ProfileDetailViewModel.swift` must not get longer. AGENTS.md "Lint" lists it.

extension ProfileDetailViewModel {
    public func photoTapped(identifier: String) {
        photoRequest += 1
        state.fullscreenPhotoIdentifier = identifier
    }

    /// Opens the photo of an event. The photo can come from another device, so this finds its
    /// local identifier on this device first. When the photo is not on this device, nothing opens.
    public func photoTapped(_ event: BrushingEvent) async {
        photoRequest += 1
        let request = photoRequest
        guard let identifier = await photoService.photoIdentifierOnThisDevice(for: event),
              request == photoRequest else { return }
        photoTapped(identifier: identifier)
    }

    // MARK: - Album check

    /// The input of the album check. The view runs `albumCheckNeeded()` each time it changes.
    public struct AlbumCheckKey: Equatable, Sendable {
        struct Input: Equatable, Sendable {
            var selections: [ProfileAlbumSelection]
            var legacyIdentifier: String?
        }

        let input: Input?
        /// A refresh, for example when the app becomes active, checks again. Photos can change
        /// while the app is in the background.
        let refreshGeneration: Int
    }

    /// The input of the album check: the album entries and the album column of the profile,
    /// and the refresh count. It changes with a sync change, a save, and a refresh.
    public var albumCheckKey: AlbumCheckKey {
        AlbumCheckKey(
            input: activity.profile.map {
                AlbumCheckKey.Input(selections: albumSelections, legacyIdentifier: $0.selectedAlbumIdentifier)
            },
            refreshGeneration: refreshGeneration
        )
    }

    /// Finds the album of the profile on this device, for the "Choose <name>'s album on this
    /// iPhone" message. The cloud identifier mapping is async, so the view calls this in a
    /// task for each new `albumCheckKey`.
    /// A cancelled check, or a check whose key changed while Photos mapped, publishes nothing.
    /// A newer check runs for the new key.
    public func albumCheckNeeded() async {
        let key = albumCheckKey
        guard let input = key.input else { return }
        let resolution = await AlbumResolver.resolve(
            selections: input.selections,
            legacyIdentifier: input.legacyIdentifier,
            photoService: photoService
        )
        guard !Task.isCancelled, albumCheckKey == key else { return }
        checkedAlbum = (input, resolution.availability)
    }

    /// The availability from the last album check, when it checked the current album entries
    /// and album column. Nil until then, so no message shows for an album that is not checked.
    var currentAlbumAvailability: AlbumAvailability? {
        guard let checkedAlbum, checkedAlbum.input == albumCheckKey.input else { return nil }
        return checkedAlbum.availability
    }

    public func fullscreenPhotoDismissed() {
        photoRequest += 1
        state.fullscreenPhotoIdentifier = nil
    }

    /// - Parameter albumAvailability: Nil when the profile has no album.
    nonisolated static func makeStatusMessages(
        profileName: String,
        isBirthday: Bool,
        albumAvailability: AlbumAvailability?
    ) -> [ViewState.StatusMessageModel] {
        var messages: [ViewState.StatusMessageModel] = []

        // The album identifier came from another device by iCloud sync. Keep it, because the
        // album is still on that device. Ask for an album on this device.
        if albumAvailability == .notFound {
            messages.append(
                ViewState.StatusMessageModel(
                    id: "albumNotFound",
                    text: "Choose \(profileName)'s album on this iPhone",
                    systemImage: "photo.on.rectangle.angled",
                    tone: .warning,
                    action: .chooseAlbum
                )
            )
        }

        if isBirthday {
            messages.append(
                ViewState.StatusMessageModel(
                    id: "birthday",
                    text: "Happy Birthday, \(profileName)!",
                    systemImage: "birthday.cake",
                    tone: .success
                )
            )
        }

        return messages
    }
}
