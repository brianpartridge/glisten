//
//  TokenCalculationsTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@Suite
@MainActor
struct TokenCalculationsTests {
    private let profileID = UUID(-1)
    private let brushingEventID = UUID(-2)

    @Test func singleBrushEarnsOneToken() throws {
        let now = testNow
        let event = BrushingEvent(profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [event],
            now: now,
            calendar: testCalendar
        )
        try #require(entries.count == 1)
        #expect(entries[0].reason == .brushSession)
        #expect(entries[0].amount == 1)
    }

    @Test func dailyGoalBonusOnSecondBrush() {
        let now = testNow
        let first = BrushingEvent(profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let second = BrushingEvent(profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [first, second],
            now: now,
            calendar: testCalendar
        )
        #expect(entries.count == 2)
        #expect(entries.map(\.reason).contains(.brushSession))
        #expect(entries.map(\.reason).contains(.dailyGoalBonus))
        #expect(!entries.map(\.reason).contains(.streakBonus))
    }

    @Test func streakBonusWhenDailyGoalMetWithActiveStreak() {
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let ye1 = BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!)
        let ye2 = BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!)
        let t1 = BrushingEvent(profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [ye1, ye2, t1, t2],
            now: now,
            calendar: testCalendar
        )
        #expect(entries.count == 3)
        #expect(entries.map(\.reason).contains(.brushSession))
        #expect(entries.map(\.reason).contains(.dailyGoalBonus))
        #expect(entries.map(\.reason).contains(.streakBonus))
    }

    @Test func noBonusOnThirdBrushOfDay() throws {
        let now = testNow
        let e1 = BrushingEvent(profileID: profileID, timestamp: now.addingTimeInterval(-120))
        let e2 = BrushingEvent(profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let e3 = BrushingEvent(profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [e1, e2, e3],
            now: now,
            calendar: testCalendar
        )
        try #require(entries.count == 1)
        #expect(entries[0].reason == .brushSession)
    }

    @Test func noBonusOnFirstDayOfStreak() {
        let now = testNow
        let t1 = BrushingEvent(profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [t1, t2],
            now: now,
            calendar: testCalendar
        )
        #expect(entries.count == 2)
        #expect(!entries.map(\.reason).contains(.streakBonus))
    }

    @Test func allEntriesHaveCorrectProfileID() {
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let ye1 = BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!)
        let ye2 = BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!)
        let t1 = BrushingEvent(profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [ye1, ye2, t1, t2],
            now: now,
            calendar: testCalendar
        )
        #expect(entries.allSatisfy { $0.profileID == profileID })
    }

    @Test func allEntriesReferenceBrushingEventID() {
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let ye1 = BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!)
        let ye2 = BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!)
        let t1 = BrushingEvent(profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [ye1, ye2, t1, t2],
            now: now,
            calendar: testCalendar
        )
        #expect(entries.allSatisfy { $0.brushingEventID == brushingEventID })
    }

    @Test func allEntriesHaveSameTimestamp() {
        let now = testNow
        let cal = testCalendar
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let ye1 = BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!)
        let ye2 = BrushingEvent(profileID: profileID, timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!)
        let t1 = BrushingEvent(profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [ye1, ye2, t1, t2],
            now: now,
            calendar: testCalendar
        )
        #expect(entries.allSatisfy { $0.timestamp == now })
    }
}
