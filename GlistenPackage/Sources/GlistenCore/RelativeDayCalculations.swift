//
//  RelativeDayCalculations.swift
//  GlistenCore
//

import Foundation

public enum RelativeDayCalculations {
    /// Where the day name goes in a sentence. It sets the capitalization of a named day.
    public enum Context: Sendable {
        /// "Yesterday was missed."
        case beginningOfSentence
        /// "... for yesterday."
        case middleOfSentence
    }

    /// A localized name for `day`, relative to `now` in `calendar`.
    ///
    /// Today and yesterday get a named day, such as "Today" or "Yesterday" in English and
    /// "Hier" in French. Other days get the medium date, such as "Nov 8, 2026".
    /// The words come from the calendar's locale (`en_US_POSIX` if it has none).
    ///
    /// Do not use `DateFormatter.doesRelativeDateFormatting` for this. It compares with the
    /// system clock, so it cannot use an injected `now`. `RelativeDateTimeFormatter` turns a
    /// day count into words and does not read the clock, so this function counts the days itself.
    public static func dayName(
        for day: Date,
        now: Date,
        calendar: Calendar,
        context: Context = .beginningOfSentence
    ) -> String {
        let locale = calendar.locale ?? Locale(identifier: "en_US_POSIX")
        if let dayCount = namedDayCount(for: day, now: now, calendar: calendar) {
            let formatter = RelativeDateTimeFormatter()
            formatter.calendar = calendar
            formatter.locale = locale
            formatter.dateTimeStyle = .named
            formatter.unitsStyle = .full
            switch context {
            case .beginningOfSentence:
                formatter.formattingContext = .beginningOfSentence
            case .middleOfSentence:
                formatter.formattingContext = .middleOfSentence
            }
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

    /// The day with its preposition, for the middle of an English sentence:
    /// "for today", "for yesterday", or "on Nov 8, 2026".
    ///
    /// The preposition is English, as is the rest of each Streak Keeper sentence.
    /// The day name is localized. See `dayName(for:now:calendar:context:)`.
    public static func dayPhrase(for day: Date, now: Date, calendar: Calendar) -> String {
        let name = dayName(for: day, now: now, calendar: calendar, context: .middleOfSentence)
        if namedDayCount(for: day, now: now, calendar: calendar) != nil {
            return "for \(name)"
        }
        return "on \(name)"
    }

    /// 0 for today and -1 for yesterday. Nil for any other day.
    private static func namedDayCount(for day: Date, now: Date, calendar: Calendar) -> Int? {
        let dayCount = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: day)
        ).day ?? 0
        return dayCount == 0 || dayCount == -1 ? dayCount : nil
    }
}
