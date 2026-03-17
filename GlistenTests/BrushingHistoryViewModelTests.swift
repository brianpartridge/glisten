//
//  BrushingHistoryViewModelTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import Glisten

@MainActor
struct BrushingHistoryViewModelTests {

    @Test func initialStateReflectsProfile() {
        let profile = Profile(
            name: "Emma",
            tintColor: .pink,
            brushingEvents: [
                BrushingEvent(timestamp: Date()),
                BrushingEvent(timestamp: Date().addingTimeInterval(-3600))
            ]
        )
        let vm = BrushingHistoryViewModel(profile: profile, photoService: PhotoService())

        #expect(vm.state.totalCount == 2)
        #expect(vm.state.profileTintColorRawValue == ProfileColor.pink.rawValue)
        #expect(vm.state.hasEvents == true)
        #expect(vm.state.shouldLoadThumbnails == false)
        #expect(vm.groupedEvents.isEmpty == false)
    }

    @Test func emptyProfileHasNoEvents() {
        let profile = Profile(name: "Empty")
        let vm = BrushingHistoryViewModel(profile: profile, photoService: PhotoService())

        #expect(vm.state.totalCount == 0)
        #expect(vm.state.hasEvents == false)
        #expect(vm.groupedEvents.isEmpty)
    }

    @Test func viewAppearedSetsShouldLoadThumbnails() {
        let profile = Profile(name: "Test")
        let vm = BrushingHistoryViewModel(profile: profile, photoService: PhotoService())

        #expect(vm.state.shouldLoadThumbnails == false)
        vm.viewAppeared()
        #expect(vm.state.shouldLoadThumbnails == true)
    }

    @Test func photoTappedSetsIdentifierAndShowsFullscreen() {
        let profile = Profile(name: "Test")
        let vm = BrushingHistoryViewModel(profile: profile, photoService: PhotoService())

        vm.photoTapped(identifier: "photo-123")
        #expect(vm.state.selectedPhotoIdentifier == "photo-123")
        #expect(vm.state.showingFullscreenPhoto == true)
    }

    @Test func longestStreakComputedFromEvents() {
        let cal = Calendar.current
        // 3 consecutive completed days
        var events: [BrushingEvent] = []
        for dayOffset in 0..<3 {
            let day = cal.date(byAdding: .day, value: -dayOffset, to: Date())!
            let morning = cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
            let evening = cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
            events.append(BrushingEvent(timestamp: morning))
            events.append(BrushingEvent(timestamp: evening))
        }
        let profile = Profile(name: "Test", brushingEvents: events)
        let vm = BrushingHistoryViewModel(profile: profile, photoService: PhotoService())

        #expect(vm.state.longestStreak == 3)
    }

    @Test func longestStreakZeroWithNoCompleteDays() {
        // Single brush per day doesn't count
        let events = [BrushingEvent(timestamp: Date())]
        let profile = Profile(name: "Test", brushingEvents: events)
        let vm = BrushingHistoryViewModel(profile: profile, photoService: PhotoService())

        #expect(vm.state.longestStreak == 0)
    }

    @Test func fullscreenPhotoDismissedClearsState() {
        let profile = Profile(name: "Test")
        let vm = BrushingHistoryViewModel(profile: profile, photoService: PhotoService())

        vm.photoTapped(identifier: "photo-123")
        vm.fullscreenPhotoDismissed()
        #expect(vm.state.selectedPhotoIdentifier == nil)
        #expect(vm.state.showingFullscreenPhoto == false)
    }
}
