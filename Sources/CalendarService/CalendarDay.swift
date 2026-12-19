import Foundation

/// A day of the calendar, as the person's calendar names it: its year, month and day, in no time
/// zone.
public struct CalendarDay: Hashable, Sendable, Comparable {
    /// The year, in the Gregorian calendar.
    public let year: Int
    /// The month, 1 for January through 12 for December.
    public let month: Int
    /// The day of the month, from 1.
    public let day: Int

    /// The day of `year`, `month` and `day`.
    ///
    /// - Parameters:
    ///   - year: The year, in the Gregorian calendar.
    ///   - month: The month, 1 for January through 12 for December.
    ///   - day: The day of the month, from 1.
    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar`, in its time zone.
    ///
    /// - Parameters:
    ///   - date: Any moment of the day.
    ///   - calendar: The calendar and time zone the day is counted in.
    public init(_ date: Date, in calendar: Calendar) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        // Every Gregorian date has all three; zeros stand in rather than a force unwrap for another
        // calendar that might leave one out.
        self.init(year: components.year ?? 0, month: components.month ?? 0, day: components.day ?? 0)
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}
