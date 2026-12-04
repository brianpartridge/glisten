//
//  BirthdayCheckTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenLogic

struct BirthdayCheckTests {

    private func date(month: Int, day: Int, year: Int = 2025) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    @Test func matchingBirthday() {
        let birthday = date(month: 3, day: 15, year: 1990)
        let today = date(month: 3, day: 15, year: 2025)
        #expect(BirthdayCheck.isBirthday(birthday, referenceDate: today, calendar: utcCalendar))
    }

    @Test func dayMismatch() {
        let birthday = date(month: 3, day: 15)
        let today = date(month: 3, day: 16)
        #expect(!BirthdayCheck.isBirthday(birthday, referenceDate: today, calendar: utcCalendar))
    }

    @Test func monthMismatch() {
        let birthday = date(month: 3, day: 15)
        let today = date(month: 4, day: 15)
        #expect(!BirthdayCheck.isBirthday(birthday, referenceDate: today, calendar: utcCalendar))
    }

    @Test func sameYearMatch() {
        let birthday = date(month: 6, day: 1, year: 2025)
        let today = date(month: 6, day: 1, year: 2025)
        #expect(BirthdayCheck.isBirthday(birthday, referenceDate: today, calendar: utcCalendar))
    }

    @Test func leapDayBirthday() {
        let birthday = date(month: 2, day: 29, year: 2000)
        let today = date(month: 2, day: 29, year: 2024)
        #expect(BirthdayCheck.isBirthday(birthday, referenceDate: today, calendar: utcCalendar))
    }
}
