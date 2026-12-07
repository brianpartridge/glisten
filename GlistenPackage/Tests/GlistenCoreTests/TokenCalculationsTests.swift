//
//  TokenCalculationsTests.swift
//  GlistenTests
//

import Testing
import Dependencies
import Foundation
@testable import GlistenCore

@Suite
@MainActor
struct TokenCalculationsTests {
    private let profileID = UUID(-1)
    private let brushingEventID = UUID(-2)
    private let uuid = UUIDGenerator.incrementing

    @Test func singleBrushEarnsOneToken() throws {
        let now = testNow
        let event = BrushingEvent(id: UUID(-1001), profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [event],
            now: now,
            calendar: testCalendar,
            makeID: { uuid() }
        )
        try #require(entries.count == 1)
        #expect(entries[0].reason == .brushSession)
        #expect(entries[0].amount == 1)
    }

    @Test func dailyGoalBonusOnSecondBrush() {
        let now = testNow
        let first = BrushingEvent(id: UUID(-1002), profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let second = BrushingEvent(id: UUID(-1003), profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [first, second],
            now: now,
            calendar: testCalendar,
            makeID: { uuid() }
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
        let ye1 = BrushingEvent(
            id: UUID(-1004),
            profileID: profileID,
            timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!
        )
        let ye2 = BrushingEvent(
            id: UUID(-1005),
            profileID: profileID,
            timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!
        )
        let t1 = BrushingEvent(id: UUID(-1006), profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(id: UUID(-1007), profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [ye1, ye2, t1, t2],
            now: now,
            calendar: testCalendar,
            makeID: { uuid() }
        )
        #expect(entries.count == 3)
        #expect(entries.map(\.reason).contains(.brushSession))
        #expect(entries.map(\.reason).contains(.dailyGoalBonus))
        #expect(entries.map(\.reason).contains(.streakBonus))
        // Each entry gets its id from `makeID`, in order.
        #expect(entries.map(\.id) == [UUID(0), UUID(1), UUID(2)])
    }

    @Test func noBonusOnThirdBrushOfDay() throws {
        let now = testNow
        let e1 = BrushingEvent(id: UUID(-1008), profileID: profileID, timestamp: now.addingTimeInterval(-120))
        let e2 = BrushingEvent(id: UUID(-1009), profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let e3 = BrushingEvent(id: UUID(-1010), profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [e1, e2, e3],
            now: now,
            calendar: testCalendar,
            makeID: { uuid() }
        )
        try #require(entries.count == 1)
        #expect(entries[0].reason == .brushSession)
    }

    @Test func noBonusOnFirstDayOfStreak() {
        let now = testNow
        let t1 = BrushingEvent(id: UUID(-1011), profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(id: UUID(-1012), profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [t1, t2],
            now: now,
            calendar: testCalendar,
            makeID: { uuid() }
        )
        #expect(entries.count == 2)
        #expect(!entries.map(\.reason).contains(.streakBonus))
    }

    @Test func allEntriesHaveCorrectProfileID() {
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let ye1 = BrushingEvent(
            id: UUID(-1013),
            profileID: profileID,
            timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!
        )
        let ye2 = BrushingEvent(
            id: UUID(-1014),
            profileID: profileID,
            timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!
        )
        let t1 = BrushingEvent(id: UUID(-1015), profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(id: UUID(-1016), profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [ye1, ye2, t1, t2],
            now: now,
            calendar: testCalendar,
            makeID: { uuid() }
        )
        #expect(entries.allSatisfy { $0.profileID == profileID })
    }

    @Test func allEntriesReferenceBrushingEventID() {
        let cal = testCalendar
        let now = testNow
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let ye1 = BrushingEvent(
            id: UUID(-1017),
            profileID: profileID,
            timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!
        )
        let ye2 = BrushingEvent(
            id: UUID(-1018),
            profileID: profileID,
            timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!
        )
        let t1 = BrushingEvent(id: UUID(-1019), profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(id: UUID(-1020), profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [ye1, ye2, t1, t2],
            now: now,
            calendar: testCalendar,
            makeID: { uuid() }
        )
        #expect(entries.allSatisfy { $0.brushingEventID == brushingEventID })
    }

    @Test func allEntriesHaveSameTimestamp() {
        let now = testNow
        let cal = testCalendar
        let yesterday = cal.date(byAdding: .day, value: -1, to: now)!
        let ye1 = BrushingEvent(
            id: UUID(-1021),
            profileID: profileID,
            timestamp: cal.date(bySettingHour: 8, minute: 0, second: 0, of: yesterday)!
        )
        let ye2 = BrushingEvent(
            id: UUID(-1022),
            profileID: profileID,
            timestamp: cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday)!
        )
        let t1 = BrushingEvent(id: UUID(-1023), profileID: profileID, timestamp: now.addingTimeInterval(-60))
        let t2 = BrushingEvent(id: UUID(-1024), profileID: profileID, timestamp: now)
        let entries = TokenCalculations.entries(
            profileID: profileID,
            brushingEventID: brushingEventID,
            allEventsAfterSave: [ye1, ye2, t1, t2],
            now: now,
            calendar: testCalendar,
            makeID: { uuid() }
        )
        #expect(entries.allSatisfy { $0.timestamp == now })
    }
}
