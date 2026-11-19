//
//  EventGrouping.swift
//  Glisten
//

import Foundation

public enum EventGrouping {
    /// Returns events sorted by timestamp descending (newest first).
    public static func sortedDescending(_ events: [BrushingEvent]) -> [BrushingEvent] {
        events.sorted(by: { $0.timestamp > $1.timestamp })
    }

    /// Groups events by month/year, returning tuples of (label, events) sorted newest-month first.
    ///
    /// Groups and sorts by the month-start date in `calendar`, so months follow the time zone and
    /// the eras of `calendar`. The label is built last, with an explicit en_US locale for
    /// deterministic output: "March 2025" for a Gregorian calendar. For a calendar with more than
    /// one era in use, such as the Japanese calendar, the label includes the era, so two months
    /// never share a label.
    public static func groupedByMonth(
        _ events: [BrushingEvent],
        calendar: Calendar = .current
    ) -> [(String, [BrushingEvent])] {
        let sorted = sortedDescending(events)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = labelIncludesEra(calendar) ? "MMMM y G" : "MMMM yyyy"

        let grouped = Dictionary(grouping: sorted) { event in
            calendar.dateInterval(of: .month, for: event.timestamp)?.start ?? event.timestamp
        }

        return grouped
            .sorted { $0.key > $1.key }
            .map { (formatter.string(from: $0.key), $0.value) }
    }

    /// Gregorian and ISO 8601 labels keep the plain "MMMM yyyy" form. Other calendars can repeat
    /// a year number in a new era, so their labels include the era.
    private static func labelIncludesEra(_ calendar: Calendar) -> Bool {
        switch calendar.identifier {
        case .gregorian, .iso8601:
            return false
        default:
            return true
        }
    }
}
