//
//  ProfileListViewModel.swift
//  Glisten
//

import Foundation

@MainActor @Observable
public final class ProfileListViewModel {
    public struct ViewState: Equatable, Sendable {
        public enum ActiveSheet: Equatable, Sendable, Identifiable {
            case parentalGate
            case createProfile
            case transfer

            public var id: Self { self }
        }

        public var activeSheet: ActiveSheet?

        public init() {}
    }

    public var state = ViewState()
    public var profileCreationViewModel: ProfileCreationViewModel?
    public var profileTransferViewModel: ProfileTransferViewModel?
    public var profiles: [Profile] = []
    public let muteWarningViewModel: MuteWarningViewModel

    public let profileManager: ProfileManager
    public let navigationStore: NavigationStore
    private let makePhotoService: @MainActor () -> any PhotoService
    private let albumTitleProvider: ((String) -> String?)?
    private let onUpdateTipParameters: ((Int, Bool) -> Void)?
    private let deviceMuteMonitor: DeviceMuteMonitor
    private let notificationScheduler: any NotificationScheduler
    private let brushingActivityServices: BrushingActivityServices

    public init(
        profileManager: ProfileManager,
        navigationStore: NavigationStore,
        makePhotoService: @MainActor @escaping () -> any PhotoService,
        albumTitleProvider: ((String) -> String?)? = nil,
        onUpdateTipParameters: ((Int, Bool) -> Void)? = nil,
        deviceMuteMonitor: DeviceMuteMonitor = DeviceMuteMonitor(),
        notificationScheduler: any NotificationScheduler = FakeNotificationScheduler(),
        brushingActivityServices: BrushingActivityServices = BrushingActivityServices()
    ) {
        self.profileManager = profileManager
        self.navigationStore = navigationStore
        self.makePhotoService = makePhotoService
        self.albumTitleProvider = albumTitleProvider
        self.onUpdateTipParameters = onUpdateTipParameters
        self.deviceMuteMonitor = deviceMuteMonitor
        self.muteWarningViewModel = MuteWarningViewModel(deviceMuteMonitor: deviceMuteMonitor)
        self.notificationScheduler = notificationScheduler
        self.brushingActivityServices = brushingActivityServices
        refreshProfiles()
        autoSelectSingleProfile()
    }

    // MARK: - Actions

    public func addProfileButtonTapped() {
        state.activeSheet = .createProfile
        profileCreationViewModel = ProfileCreationViewModel(
            profileManager: profileManager,
            dismiss: { [weak self] in
                self?.dismissCreationSheet()
            },
            onProfileCreated: { [weak self] profile in
                self?.profileCreated(profile)
            },
            albumTitleProvider: albumTitleProvider,
            notificationScheduler: notificationScheduler
        )
    }

    public func profileSelected(_ profile: Profile) {
        navigationStore.navigateToProfile(id: profile.id)
    }

    /// Called when the user pages to another profile from the detail screen.
    public func pageSelected(id: UUID) {
        guard navigationStore.selectedProfileId != id,
              profiles.contains(where: { $0.id == id })
        else { return }
        navigationStore.selectedProfileId = id
    }

    public func makeProfileDetailViewModel(for profileId: UUID) -> ProfileDetailViewModel {
        ProfileDetailViewModel(
            profileManager: profileManager,
            profileId: profileId,
            photoService: makePhotoService(),
            onProfileDeleted: { [weak self] in
                self?.navigationStore.clearNavigation()
            },
            onUpdateTipParameters: onUpdateTipParameters,
            deviceMuteMonitor: deviceMuteMonitor,
            albumTitleProvider: albumTitleProvider,
            notificationScheduler: notificationScheduler,
            brushingActivityServices: brushingActivityServices
        )
    }

    public func transferButtonTapped() {
        profileTransferViewModel = ProfileTransferViewModel(
            profileManager: profileManager,
            dismiss: { [weak self] in
                self?.dismissTransferSheet()
            }
        )
        state.activeSheet = .transfer
    }

    public func refreshProfiles() {
        profiles = profileManager.profiles
    }

    public func navigateToProfile(id: UUID) {
        refreshProfiles()
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        profileSelected(profile)
    }

    #if targetEnvironment(simulator)
    public func duplicateProfile(_ profile: Profile) {
        let copy = Profile(
            name: "\(profile.name) COPY",
            birthday: profile.birthday,
            avatarImageData: profile.avatarImageData,
            selectedAlbumIdentifier: profile.selectedAlbumIdentifier,
            imageRevealStyle: profile.imageRevealStyle,
            tintColor: profile.tintColor,
            brushingReminder: profile.brushingReminder
        )
        profileManager.addProfile(copy)
        for event in profileManager.events(for: profile.id) {
            profileManager.addEvent(BrushingEvent(profileID: copy.id, timestamp: event.timestamp, photoLocalIdentifier: event.photoLocalIdentifier))
        }
        refreshProfiles()
    }
    #endif

    public func checkOnboardingCreate() {
        if navigationStore.shouldShowOnboardingCreate {
            navigationStore.shouldShowOnboardingCreate = false
            addProfileButtonTapped()
        }
    }

    // MARK: - Private

    private func dismissTransferSheet() {
        state.activeSheet = nil
        profileTransferViewModel = nil
        refreshProfiles()
    }

    private func dismissCreationSheet() {
        state.activeSheet = nil
        profileCreationViewModel = nil
        refreshProfiles()
    }

    private func autoSelectSingleProfile() {
        if profiles.count == 1, let profile = profiles.first {
            profileSelected(profile)
        }
    }

    private func profileCreated(_ profile: Profile) {
        refreshProfiles()
        profileSelected(profile)
    }
}
