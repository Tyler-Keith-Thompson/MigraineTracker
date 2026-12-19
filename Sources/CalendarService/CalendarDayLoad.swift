import Foundation

/// How busy one day of the person's calendar is: the hours its events book, and how many it holds.
public struct CalendarDayLoad: Hashable, Sendable {
    /// The hours of the day that at least one event with a time books, overlapping events counted
    /// once: from 0 to the day's length.
    public let bookedHours: Double
    /// How many events with a time take place, at least in part, on the day.
    public let timedEvents: Int
    /// How many all-day events fall on the day; they book no hours.
    public let allDayEvents: Int

    /// A day's load, as given.
    ///
    /// - Parameters:
    ///   - bookedHours: The hours events with a time book, overlaps counted once.
    ///   - timedEvents: How many events with a time take place on the day.
    ///   - allDayEvents: How many all-day events fall on it.
    public init(bookedHours: Double, timedEvents: Int, allDayEvents: Int) {
        self.bookedHours = bookedHours
        self.timedEvents = timedEvents
        self.allDayEvents = allDayEvents
    }

    /// A day with no events.
    public static let free = CalendarDayLoad(bookedHours: 0, timedEvents: 0, allDayEvents: 0)
}
