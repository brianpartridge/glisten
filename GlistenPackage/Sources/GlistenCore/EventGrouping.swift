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
    /// Uses explicit en_US locale for deterministic output in tests.
    public static func groupedByMonth(_ events: [BrushingEvent]) -> [(String, [BrushingEvent])] {
        let sorted = sortedDescending(events)
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        formatter.locale = Locale(identifier: "en_US")

        let grouped = Dictionary(grouping: sorted) { event in
            formatter.string(from: event.timestamp)
        }

        return grouped.sorted { left, right in
            guard let leftDate = formatter.date(from: left.key),
                  let rightDate = formatter.date(from: right.key) else {
                return false
            }
            return leftDate > rightDate
        }
    }
}
