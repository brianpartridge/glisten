//
//  ProfileEditSaveTests.swift
//  GlistenTests
//

import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

/// 2026-06-15 12:00 UTC.
private let referenceNow = Date(timeIntervalSince1970: 1_781_524_800)

/// 2026-06-01 00:00 UTC.
private let streakStart = Date(timeIntervalSince1970: 1_780_272_000)

private func birthday(month: Int, day: Int) -> Date {
    Calendar.fixed().date(from: DateComponents(year: 2000, month: month, day: day))!
}

private let storedProfile = Profile(
    id: UUID(uuidString: "00000000-0000-0000-0000-0000000034A1")!,
    name: "Emma",
    birthday: birthday(month: 4, day: 9),
    avatarImageData: Data("old avatar".utf8),
    selectedAlbumIdentifier: "album-old",
    imageRevealStyle: .fade,
    tintColor: .pink,
    brushingReminder: .default
)

@Suite(.dependencies {
    $0.date = .constant(referenceNow)
    $0.calendar = .fixed()
    try $0.bootstrapDatabase()
})
@MainActor
struct ProfileEditSaveTests {

    @Test func editKeepsTheMilestoneRecord() throws {
        let manager = ProfileManager()
        manager.addProfile(storedProfile)
        let record = StreakMilestoneCalculations.Record(milestone: 7, streakStart: streakStart)
        manager.setMilestoneRecord(record, for: storedProfile.id)
        let opened = try #require(manager.getProfile(by: storedProfile.id))

        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: opened, dismiss: {})
        vm.state.name = "Emma Rose"
        vm.saveButtonTapped()

        #expect(manager.getProfile(by: storedProfile.id)?.name == "Emma Rose")
        #expect(manager.milestoneRecord(for: storedProfile.id) == record)
        #expect(ProfileManager().milestoneRecord(for: storedProfile.id) == record)
    }

    @Test func editKeepsAMilestoneThatChangedWhileTheFormWasOpen() {
        let manager = ProfileManager()
        manager.addProfile(storedProfile)
        var saved: Profile?
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: storedProfile,
            dismiss: {},
            onProfileCreated: { saved = $0 }
        )

        let celebrated = StreakMilestoneCalculations.Record(milestone: 14, streakStart: streakStart)
        manager.setMilestoneRecord(celebrated, for: storedProfile.id)
        vm.state.tintColor = .green
        vm.saveButtonTapped()

        #expect(manager.milestoneRecord(for: storedProfile.id) == celebrated)
        #expect(ProfileManager().milestoneRecord(for: storedProfile.id) == celebrated)
        #expect(saved?.lastCelebratedMilestone == 14)
        #expect(saved?.celebratedStreakStart == streakStart)
        #expect(saved?.tintColor == .green)
    }

    @Test func eachFormFieldSaves() {
        let manager = ProfileManager()
        manager.addProfile(storedProfile)
        var dismissed = false
        var saved: Profile?
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: storedProfile,
            dismiss: { dismissed = true },
            onProfileCreated: { saved = $0 }
        )
        let reminder = BrushingReminder(
            morningEnabled: true,
            morningHour: 6,
            morningMinute: 45,
            eveningEnabled: true,
            eveningHour: 20,
            eveningMinute: 15
        )

        vm.state.name = "  Emma Rose  "
        vm.state.birthdayMonth = 11
        vm.state.birthdayDay = 23
        vm.imageSelected(Data("new avatar".utf8))
        vm.albumSelected(identifier: "album-new", title: "Beach")
        vm.state.imageRevealStyle = .pixelate
        vm.state.tintColor = .orange
        vm.state.brushingReminder = reminder
        vm.saveButtonTapped()

        let expected = Profile(
            id: storedProfile.id,
            name: "Emma Rose",
            birthday: birthday(month: 11, day: 23),
            avatarImageData: Data("new avatar".utf8),
            selectedAlbumIdentifier: "album-new",
            imageRevealStyle: .pixelate,
            tintColor: .orange,
            brushingReminder: reminder
        )
        #expect(manager.profiles == [expected])
        #expect(ProfileManager().profiles == [expected])
        #expect(saved == expected)
        #expect(dismissed)
    }

    @Test func clearingTheAlbumSavesNil() {
        let manager = ProfileManager()
        manager.addProfile(storedProfile)
        let vm = ProfileCreationViewModel(profileManager: manager, existingProfile: storedProfile, dismiss: {})

        vm.state.selectedAlbumIdentifier = nil
        vm.saveButtonTapped()

        #expect(manager.getProfile(by: storedProfile.id)?.selectedAlbumIdentifier == nil)
    }

    @Test func createPathInsertsANewProfile() throws {
        let manager = ProfileManager()
        manager.addProfile(storedProfile)
        var dismissed = false
        var created: Profile?
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            dismiss: { dismissed = true },
            onProfileCreated: { created = $0 }
        )

        vm.state.name = "Liam"
        vm.state.birthdayMonth = 2
        vm.state.birthdayDay = 29
        vm.imageSelected(Data("liam".utf8))
        vm.state.tintColor = .purple
        vm.saveButtonTapped()

        let liam = try #require(created)
        #expect(manager.profiles.count == 2)
        #expect(liam.name == "Liam")
        #expect(liam.birthday == birthday(month: 2, day: 29))
        #expect(liam.tintColor == .purple)
        #expect(liam.lastCelebratedMilestone == 0)
        #expect(liam.celebratedStreakStart == nil)
        #expect(manager.profiles.contains { $0 == liam })
        #expect(manager.getProfile(by: storedProfile.id) == storedProfile)
        #expect(dismissed)
    }

    @Test func savingAProfileThatWasDeletedWhileTheFormWasOpenDoesNotCreateIt() {
        let manager = ProfileManager()
        manager.addProfile(storedProfile)
        var dismissed = false
        var callbackCalled = false
        let vm = ProfileCreationViewModel(
            profileManager: manager,
            existingProfile: storedProfile,
            dismiss: { dismissed = true },
            onProfileCreated: { _ in callbackCalled = true }
        )

        manager.deleteProfile(storedProfile)
        vm.state.name = "Emma Rose"
        vm.saveButtonTapped()

        #expect(manager.profiles.isEmpty)
        #expect(ProfileManager().profiles.isEmpty)
        #expect(callbackCalled == false)
        #expect(dismissed)
    }

    @Test func updateProfileWithAnEditWritesOnlyTheFormColumns() {
        let manager = ProfileManager()
        manager.addProfile(storedProfile)
        let record = StreakMilestoneCalculations.Record(milestone: 30, streakStart: streakStart)
        manager.setMilestoneRecord(record, for: storedProfile.id)

        var edit = ProfileEdit(storedProfile)
        edit.name = "Em"
        let updated = manager.updateProfile(id: storedProfile.id, with: edit)

        var expected = storedProfile
        expected.name = "Em"
        expected.lastCelebratedMilestone = 30
        expected.celebratedStreakStart = streakStart
        #expect(updated == expected)
        #expect(manager.profiles == [expected])
    }

    @Test func updateProfileOfAnUnknownProfileReturnsNilAndCreatesNothing() {
        let manager = ProfileManager()

        let updated = manager.updateProfile(id: storedProfile.id, with: ProfileEdit(storedProfile))
        manager.updateProfile(storedProfile)

        #expect(updated == nil)
        #expect(manager.profiles.isEmpty)
    }
}
