//
//  RelativeDayCalculationsTests.swift
//  GlistenTests
//

import Foundation
import Testing
@testable import GlistenCore

struct RelativeDayCalculationsTests {
    private func calendar(_ localeIdentifier: String, timeZone: String = "UTC") -> Calendar {
        var calendar = Calendar.fixed(timeZone)
        calendar.locale = Locale(identifier: localeIdentifier)
        return calendar
    }

    private func dayName(_ dayOffset: Int, calendar: Calendar) -> String {
        let day = calendar.date(byAdding: .day, value: dayOffset, to: testNow)!
        let date = calendar.date(bySettingHour: 1, minute: 0, second: 0, of: day)!
        return RelativeDayCalculations.dayName(for: date, now: testNow, calendar: calendar)
    }

    @Test func todayAndYesterdayInEnglish() {
        let english = calendar("en_US")
        #expect(dayName(0, calendar: english) == "Today")
        #expect(dayName(-1, calendar: english) == "Yesterday")
    }

    @Test func otherDaysUseTheMediumDate() {
        let english = calendar("en_US")
        #expect(dayName(-2, calendar: english) == "Nov 8, 2026")
        #expect(dayName(-3, calendar: testCalendar) == "Nov 7, 2026")
    }

    @Test func testCalendarGivesEnglishNames() {
        #expect(dayName(0, calendar: testCalendar) == "Today")
        #expect(dayName(-1, calendar: testCalendar) == "Yesterday")
    }

    @Test func namesAreLocalized() {
        let french = calendar("fr_FR")
        #expect(dayName(0, calendar: french) == "Aujourd’hui")
        #expect(dayName(-1, calendar: french) == "Hier")
        #expect(dayName(-2, calendar: french) == "8 nov. 2026")

        let german = calendar("de_DE")
        #expect(dayName(0, calendar: german) == "Heute")
        #expect(dayName(-1, calendar: german) == "Gestern")
    }

    @Test func usesTheInjectedNowNotTheSystemClock() {
        // The reference date is in 2001, so the system clock would not say "Yesterday".
        let english = calendar("en_US")
        let longAgo = Date(timeIntervalSinceReferenceDate: 43_200)
        let dayBefore = english.date(byAdding: .day, value: -1, to: longAgo)!
        #expect(RelativeDayCalculations.dayName(for: dayBefore, now: longAgo, calendar: english) == "Yesterday")
    }

    @Test func usesTheCalendarTimeZone() {
        // testNow is 10:40 UTC on 10 November, which is 19:40 the same day in Tokyo.
        // 23:00 UTC on 9 November is 08:00 on 10 November in Tokyo: today there, yesterday in UTC.
        let utc = calendar("en_US")
        let tokyo = calendar("en_US", timeZone: "Asia/Tokyo")
        let day = utc.date(byAdding: .day, value: -1, to: testNow)!
        let date = utc.date(bySettingHour: 23, minute: 0, second: 0, of: day)!
        #expect(RelativeDayCalculations.dayName(for: date, now: testNow, calendar: utc) == "Yesterday")
        #expect(RelativeDayCalculations.dayName(for: date, now: testNow, calendar: tokyo) == "Today")
    }

    // MARK: - Middle of a sentence

    private func phrase(_ dayOffset: Int, calendar: Calendar) -> String {
        let day = calendar.date(byAdding: .day, value: dayOffset, to: testNow)!
        let date = calendar.date(bySettingHour: 1, minute: 0, second: 0, of: day)!
        return RelativeDayCalculations.dayPhrase(for: date, now: testNow, calendar: calendar)
    }

    @Test func dayPhraseUsesForWithANamedDay() {
        #expect(phrase(0, calendar: testCalendar) == "for today")
        #expect(phrase(-1, calendar: testCalendar) == "for yesterday")
    }

    @Test func dayPhraseUsesOnWithADate() {
        #expect(phrase(-2, calendar: testCalendar) == "on Nov 8, 2026")
        #expect(phrase(-6, calendar: testCalendar) == "on Nov 4, 2026")
    }

    @Test func middleOfSentenceNamesAreLocalized() {
        let french = calendar("fr_FR")
        let day = french.date(byAdding: .day, value: -1, to: testNow)!
        #expect(RelativeDayCalculations.dayName(
            for: day, now: testNow, calendar: french, context: .middleOfSentence
        ) == "hier")
        #expect(RelativeDayCalculations.dayName(
            for: testNow, now: testNow, calendar: french, context: .middleOfSentence
        ) == "aujourd’hui")
    }
}
