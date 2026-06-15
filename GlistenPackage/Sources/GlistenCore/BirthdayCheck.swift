//
//  BirthdayCheck.swift
//  Glisten
//

import Foundation

public enum BirthdayCheck {
    /// Returns true if `birthday` falls on the same month and day as `referenceDate`.
    public static func isBirthday(_ birthday: Date, referenceDate: Date = Date(), calendar: Calendar = .current) -> Bool {
        let todayComponents = calendar.dateComponents([.month, .day], from: referenceDate)
        let birthdayComponents = calendar.dateComponents([.month, .day], from: birthday)
        return todayComponents.month == birthdayComponents.month && todayComponents.day == birthdayComponents.day
    }
}
