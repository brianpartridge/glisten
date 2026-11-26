//
//  ProfileCreationViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
import Dependencies
import DependenciesTestSupport
@testable import GlistenCore

@Suite(.dependencies {
    $0.calendar = .fixed()
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileCreationViewModelTests {

    @Test func newProfileDefaultState() {
        let manager = ProfileManager()
        let vm = ProfileCreationViewModel(profileManager: manager, dismiss: {})
        #expect(vm.state.name == "")
        #expect(vm.state.isEditMode == false)
        #expect(vm.avatarImageData == nil)
        #expect(vm.canSave == false)
    }

    @Test func editModePopulatesFromProfile() {
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday, tintColor: .pink)
        manager.addProfile(profile)
        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: {})
        #expect(vm.state.name == "Emma")
        #expect(vm.state.tintColor == .pink)
        #expect(vm.state.isEditMode == true)
    }

    @Test func saveCreatesNewProfile() {
        let manager = ProfileManager()
        var dismissed = false
        let vm = ProfileCreationViewModel(profileManager: manager, dismiss: { dismissed = true })
        vm.state.name = "New Kid"
        vm.imageSelected(Data("avatar".utf8))
        #expect(vm.canSave == true)
        vm.saveButtonTapped()
        #expect(manager.profiles.count == 1)
        #expect(manager.profiles.first?.name == "New Kid")
        #expect(dismissed == true)
    }

    @Test func saveStoresTheImageGenerationSetting() {
        let manager = ProfileManager()
        let vm = ProfileCreationViewModel(profileManager: manager, dismiss: {})
        #expect(vm.state.usesGeneratedImages == false)
        vm.state.name = "New Kid"
        vm.imageSelected(Data("avatar".utf8))
        vm.state.usesGeneratedImages = true
        vm.state.generatedImageStyle = .mix
        vm.saveButtonTapped()
        #expect(manager.profiles.first?.usesGeneratedImages == true)
        #expect(manager.profiles.first?.generatedImageStyle == .mix)
    }

    @Test func editChangesTheImageStyle() {
        let manager = ProfileManager()
        let profile = Profile(
            name: "Emma", birthday: testBirthday, avatarImageData: Data("a".utf8), generatedImageStyle: .sketch
        )
        manager.addProfile(profile)
        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: {})
        #expect(vm.state.generatedImageStyle == .sketch)
        vm.state.generatedImageStyle = .illustration
        vm.saveButtonTapped()
        #expect(manager.profiles.first?.generatedImageStyle == .illustration)
    }

    @Test func editTurnsOffTheImageGenerationSetting() {
        let manager = ProfileManager()
        let profile = Profile(
            name: "Emma", birthday: testBirthday, avatarImageData: Data("a".utf8), usesGeneratedImages: true
        )
        manager.addProfile(profile)
        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: {})
        #expect(vm.state.usesGeneratedImages == true)
        vm.state.usesGeneratedImages = false
        vm.saveButtonTapped()
        #expect(manager.profiles.first?.usesGeneratedImages == false)
    }

    @Test(.dependencies { $0.preparedImageStore = .inMemory() })
    func turningOffGeneratedImagesRemovesThePreparedImage() {
        @Dependency(\.preparedImageStore) var store
        let manager = ProfileManager()
        let profile = Profile(
            name: "Emma", birthday: testBirthday, avatarImageData: Data("a".utf8), usesGeneratedImages: true
        )
        manager.addProfile(profile)
        store.save(PreparedImage(imageData: Data(), seedPhotoIdentifier: "seed", style: .animation), profile.id)
        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: {})

        vm.state.usesGeneratedImages = false
        vm.saveButtonTapped()

        #expect(store.load(profile.id).isEmpty)
    }

    @Test(.dependencies { $0.preparedImageStore = .inMemory() })
    func otherEditKeepsThePreparedImage() {
        @Dependency(\.preparedImageStore) var store
        let manager = ProfileManager()
        let profile = Profile(
            name: "Emma", birthday: testBirthday, avatarImageData: Data("a".utf8), usesGeneratedImages: true
        )
        manager.addProfile(profile)
        let image = PreparedImage(imageData: Data(), seedPhotoIdentifier: "seed", style: .animation)
        store.save(image, profile.id)
        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: {})

        vm.state.name = "Emma Rose"
        vm.saveButtonTapped()

        #expect(store.load(profile.id) == [image])
    }

    @Test(.dependencies { $0.preparedImageStore = .inMemory() })
    func deleteRemovesThePreparedImage() {
        @Dependency(\.preparedImageStore) var store
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: testBirthday, usesGeneratedImages: true)
        manager.addProfile(profile)
        store.save(PreparedImage(imageData: Data(), seedPhotoIdentifier: "seed", style: .animation), profile.id)
        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: {})

        vm.deleteConfirmed()

        #expect(store.load(profile.id).isEmpty)
    }

    @Test func saveUpdatesExistingProfile() {
        let manager = ProfileManager()
        let profile = Profile(name: "Old Name", birthday: testBirthday, tintColor: .blue)
        manager.addProfile(profile)
        var dismissed = false
        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: { dismissed = true })
        vm.state.name = "New Name"
        vm.saveButtonTapped()
        #expect(manager.profiles.first?.name == "New Name")
        #expect(dismissed == true)
    }

    @Test func deleteCallsProfileManagerAndDismisses() {
        let manager = ProfileManager()
        let profile = Profile(name: "ToDelete", birthday: testBirthday)
        manager.addProfile(profile)
        var dismissed = false
        var deleteCalled = false
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: profile,
            dismiss: { dismissed = true },
            onProfileDeleted: { deleteCalled = true }
        )
        vm.deleteConfirmed()
        #expect(manager.profiles.isEmpty)
        #expect(dismissed == true)
        #expect(deleteCalled == true)
    }

    @Test func deleteButtonTappedShowsConfirmation() {
        let manager = ProfileManager()
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: Profile(name: "Test", birthday: testBirthday),
            dismiss: {}
        )
        #expect(vm.state.showingDeleteConfirmation == false)
        vm.deleteButtonTapped()
        #expect(vm.state.showingDeleteConfirmation == true)
    }

    @Test func cancelDismisses() {
        let manager = ProfileManager()
        var dismissed = false
        let vm = ProfileCreationViewModel(profileManager: manager, dismiss: { dismissed = true })
        vm.cancelButtonTapped()
        #expect(dismissed == true)
    }

    @Test func albumSelectedUpdatesState() {
        let manager = ProfileManager()
        let vm = ProfileCreationViewModel(profileManager: manager, dismiss: {})
        vm.albumSelected(identifier: "album-id", title: "My Album")
        #expect(vm.state.selectedAlbumIdentifier == "album-id")
        #expect(vm.state.selectedAlbumTitle == "My Album")
    }

    // MARK: - Time and calendar

    @Test(arguments: ["Pacific/Honolulu", "Asia/Tokyo"])
    func birthdayUsesCalendarDependency(timeZone: String) throws {
        let calendar = Calendar.fixed(timeZone)
        // The whole body runs in the scope, because a value that the suite trait sets
        // at the time of access wins over a value captured when the model was created.
        try withDependencies {
            $0.calendar = calendar
        } operation: {
            let manager = ProfileManager()
            let vm = ProfileCreationViewModel(profileManager: manager, dismiss: {})
            vm.state.name = "Kid"
            vm.state.birthdayMonth = 1
            vm.state.birthdayDay = 1
            vm.imageSelected(Data("avatar".utf8))
            vm.saveButtonTapped()

            let saved = try #require(manager.profiles.first)
            #expect(saved.birthday == calendar.date(from: DateComponents(year: 2000, month: 1, day: 1)))

            // Edit mode reads the month and day back with the same calendar.
            let editVM = ProfileCreationViewModel(profileManager: manager, existingProfile: saved, dismiss: {})
            #expect(editVM.state.birthdayMonth == 1)
            #expect(editVM.state.birthdayDay == 1)
        }
    }

    @Test func editModeReadsBirthdayInCalendarTimeZone() {
        // Midnight on 1 January in Tokyo is still 31 December in Honolulu.
        let tokyo = Calendar.fixed("Asia/Tokyo")
        let birthday = tokyo.date(from: DateComponents(year: 2000, month: 1, day: 1))!
        let profile = Profile(name: "Kid", birthday: birthday)
        let manager = ProfileManager()

        let tokyoVM = withDependencies {
            $0.calendar = tokyo
        } operation: {
            ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: {})
        }
        let honoluluVM = withDependencies {
            $0.calendar = Calendar.fixed("Pacific/Honolulu")
        } operation: {
            ProfileCreationViewModel(profileManager: manager, existingProfile: profile, dismiss: {})
        }
        #expect(tokyoVM.state.birthdayMonth == 1)
        #expect(tokyoVM.state.birthdayDay == 1)
        #expect(honoluluVM.state.birthdayMonth == 12)
        #expect(honoluluVM.state.birthdayDay == 31)
    }

    @Test(.dependencies {
        $0.calendar = Calendar.fixed("Europe/London")
        $0.date.now = Date(timeIntervalSince1970: 1_773_500_000) // 2026-03-14 in London
    })
    func reminderTimeBindingsUseDateAndCalendarDependencies() {
        let calendar = Calendar.fixed("Europe/London")
        let manager = ProfileManager()
        let vm = ProfileCreationViewModel(profileManager: manager, dismiss: {})
        vm.state.brushingReminder.morningHour = 7
        vm.state.brushingReminder.morningMinute = 15
        vm.state.brushingReminder.eveningHour = 19
        vm.state.brushingReminder.eveningMinute = 45

        #expect(vm.morningTimeBinding.wrappedValue
            == calendar.date(from: DateComponents(year: 2026, month: 3, day: 14, hour: 7, minute: 15)))
        #expect(vm.eveningTimeBinding.wrappedValue
            == calendar.date(from: DateComponents(year: 2026, month: 3, day: 14, hour: 19, minute: 45)))

        vm.morningTimeBinding.wrappedValue = calendar.date(
            from: DateComponents(year: 2026, month: 3, day: 14, hour: 6, minute: 30)
        )!
        vm.eveningTimeBinding.wrappedValue = calendar.date(
            from: DateComponents(year: 2026, month: 3, day: 14, hour: 20, minute: 5)
        )!
        #expect(vm.state.brushingReminder.morningHour == 6)
        #expect(vm.state.brushingReminder.morningMinute == 30)
        #expect(vm.state.brushingReminder.eveningHour == 20)
        #expect(vm.state.brushingReminder.eveningMinute == 5)
    }
}
