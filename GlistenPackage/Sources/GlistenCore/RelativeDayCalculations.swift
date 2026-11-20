//
//  RelativeDayCalculations.swift
//  GlistenCore
//

import Foundation

public enum RelativeDayCalculations {
    /// A localized name for `day`, relative to `now` in `calendar`.
    ///
    /// Today and yesterday get a named day, such as "Today" or "Yesterday" in English and
    /// "Hier" in French. Other days get the medium date, such as "Nov 8, 2026".
    /// The words come from the calendar's locale (the current locale if it has none).
    ///
    /// Do not use `DateFormatter.doesRelativeDateFormatting` for this. It compares with the
    /// system clock, so it cannot use an injected `now`. `RelativeDateTimeFormatter` turns a
    /// day count into words and does not read the clock, so this function counts the days itself.
    public static func dayName(for day: Date, now: Date, calendar: Calendar) -> String {
        let locale = calendar.locale ?? .current
        let dayCount = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: day)
        ).day ?? 0

        if dayCount == 0 || dayCount == -1 {
            let formatter = RelativeDateTimeFormatter()
            formatter.calendar = calendar
            formatter.locale = locale
            formatter.dateTimeStyle = .named
            formatter.unitsStyle = .full
            formatter.formattingContext = .beginningOfSentence
            return formatter.localizedString(from: DateComponents(day: dayCount))
        }

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: day)
    }
}
