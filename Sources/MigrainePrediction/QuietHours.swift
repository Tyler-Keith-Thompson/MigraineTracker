import Foundation

// Minutes past midnight rather than a pair of DateComponents: two numbers compare and store as they
// are, and a window that crosses midnight is the usual case, which components can't say alone.
// The end left out, so the default's 08:00 is the first minute a question may go out.
// Here rather than in the risk service: the rule that decides a question (HighRiskAlert) reads it,
// and it is pure.
/// The part of each day no question or warning goes out in: from ``start`` up to ``end``, minutes
/// past midnight on the person's clock, crossing midnight when the end comes before the start; none
/// at all when they are equal.
public struct QuietHours: Hashable, Sendable {
    /// The minutes in a day: a start or an end is below it.
    public static let minutesInADay = 24 * 60

    /// The first minute of the quiet hours, past midnight.
    public let start: Int
    /// The first minute after the quiet hours, past midnight.
    public let end: Int

    /// The quiet hours from `start` up to `end`, each in minutes past midnight.
    ///
    /// - Parameters:
    ///   - start: The first minute of the quiet hours, from 0 up to ``minutesInADay``.
    ///   - end: The first minute after them, from 0 up to ``minutesInADay``; equal to `start` for none.
    /// - Throws: ``InvalidQuietHours/startOutOfRange`` or ``InvalidQuietHours/endOutOfRange`` when
    ///   either isn't a minute of a day.
    public init(start: Int, end: Int) throws(InvalidQuietHours) {
        guard (0 ..< Self.minutesInADay).contains(start) else { throw .startOutOfRange }
        guard (0 ..< Self.minutesInADay).contains(end) else { throw .endOutOfRange }
        self.start = start
        self.end = end
    }

    /// Quiet hours of two minutes already known to be in range.
    private init(checkedStart start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    /// The quiet hours until the person picks others: 22:00 up to 08:00.
    public static let standard = QuietHours(checkedStart: 22 * 60, end: 8 * 60)

    /// No quiet hours: every minute of the day is open.
    public static let none = QuietHours(checkedStart: 0, end: 0)

    /// Whether there are no quiet hours: the start and the end are the same minute.
    public var isEmpty: Bool {
        start == end
    }

    /// Whether `date` falls in the quiet hours on `calendar`'s clock.
    ///
    /// - Parameters:
    ///   - date: The moment.
    ///   - calendar: The calendar and time zone the person's clock reads in.
    /// - Returns: `true` from the start's minute up to the end's, the end's own minute not included.
    public func contains(_ date: Date, in calendar: Calendar) -> Bool {
        let minute = calendar.minutePastMidnight(of: date)
        if start < end {
            return start <= minute && minute < end
        }
        return start > end && (minute >= start || minute < end)
    }

    // The start's clock time on the moment's day, or the day before for the part after midnight: the
    // window then began the evening before. A clock time a change to summer time skips is the moment
    // the clock jumps to, as Calendar's own matching gives it.
    /// The moment the quiet hours holding `date` began, or `nil` when `date` isn't in them.
    ///
    /// - Parameters:
    ///   - date: A moment in the quiet hours.
    ///   - calendar: The calendar and time zone the person's clock reads in.
    public func start(ofWindowContaining date: Date, in calendar: Calendar) -> Date? {
        guard contains(date, in: calendar) else { return nil }
        let day = calendar.minutePastMidnight(of: date) >= start ? date : calendar.date(byAdding: .day, value: -1, to: date) ?? date
        return calendar.date(bySettingHour: start / 60, minute: start % 60, second: 0, of: day)
    }
}

/// Why quiet hours couldn't be made.
public enum InvalidQuietHours: Error, Hashable, Sendable {
    /// The start isn't a minute of a day.
    case startOutOfRange
    /// The end isn't a minute of a day.
    case endOutOfRange
}

extension Calendar {
    /// The minutes past midnight of `date` on this calendar's clock.
    fileprivate func minutePastMidnight(of date: Date) -> Int {
        let parts = dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
