import CalendarService
import Foundation

// Written by hand: Foundation has no holiday calendar, and the rules of one country's public
// holidays are a few lines of law. US federal alone for now, as the app is US-only; another country
// is a case of its own. Rejected: a holiday package or the person's own holiday calendar from
// EventKit, which would read more of the calendar than how busy each day is.
/// The public holidays of a country, by the rules that set them.
public enum PublicHolidays: Hashable, Sendable {
    /// The eleven legal public holidays of the United States (5 U.S.C. 6103): New Year's Day,
    /// Martin Luther King Jr.'s Birthday (the third Monday of January), Washington's Birthday (the
    /// third Monday of February), Memorial Day (the last Monday of May), Juneteenth (June 19, from
    /// 2021), Independence Day, Labor Day (the first Monday of September), Columbus Day (the second
    /// Monday of October), Veterans Day (November 11), Thanksgiving (the fourth Thursday of
    /// November) and Christmas Day. A holiday on a fixed date that falls on a Saturday is observed
    /// the Friday before, and one on a Sunday the Monday after; the date and the day observed are
    /// both holidays.
    case unitedStatesFederal

    // US-only, as the weather is: another region's holidays aren't known, so they are missing there
    // rather than taken for none.
    /// The public holidays of `locale`'s region, or `nil` where the app doesn't know them: the
    /// United States' federal holidays in the United States, and none known anywhere else or with no
    /// region.
    ///
    /// - Parameter locale: The person's locale, whose region names their country.
    public static func known(in locale: Locale) -> PublicHolidays? {
        locale.region == .unitedStates ? .unitedStatesFederal : nil
    }

    /// Whether `day` is a holiday, or the day one is observed.
    ///
    /// - Parameter day: A day of the Gregorian calendar.
    public func contains(_ day: CalendarDay) -> Bool {
        switch self {
        case .unitedStatesFederal:
            // New Year's Day on a Saturday is observed on December 31 of the year before.
            (day.year ... day.year + 1).contains { year in Self.unitedStatesHolidays(in: year).contains(day) }
        }
    }

    /// The United States' holidays of `year`, and the days they are observed, some of which may
    /// fall in the year before.
    private static func unitedStatesHolidays(in year: Int) -> Set<CalendarDay> {
        let fixed = [(1, 1), (7, 4), (11, 11), (12, 25)] + (year >= 2021 ? [(6, 19)] : [])
        let observed = fixed.flatMap { month, day in
            let date = CalendarDay(year: year, month: month, day: day)
            return [date, date.observed]
        }
        let floating = [
            CalendarDay(nth: 3, weekday: .monday, month: 1, year: year),
            CalendarDay(nth: 3, weekday: .monday, month: 2, year: year),
            CalendarDay(lastWeekday: .monday, month: 5, year: year),
            CalendarDay(nth: 1, weekday: .monday, month: 9, year: year),
            CalendarDay(nth: 2, weekday: .monday, month: 10, year: year),
            CalendarDay(nth: 4, weekday: .thursday, month: 11, year: year)
        ]
        return Set(observed + floating)
    }
}

/// A day of the week, counted as the Gregorian calendar's weekday numbers are less one: Sunday 0
/// through Saturday 6.
enum Weekday: Int {
    case sunday, monday, tuesday, wednesday, thursday, friday, saturday
}

extension CalendarDay {
    // Counted in GMT, where every day is 24 hours long, so the arithmetic of days is the same
    // wherever the person is.
    /// The Gregorian calendar of GMT, which a day's weekday and the days after it are counted in.
    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// When the day begins in GMT.
    private var gmtStart: Date {
        // Every year, month and day of the Gregorian calendar names a date; the epoch stands in
        // rather than a force unwrap.
        Self.gregorian.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    /// The day of the week.
    var weekday: Weekday {
        Weekday(rawValue: Self.gregorian.component(.weekday, from: gmtStart) - 1) ?? .sunday
    }

    /// The day `days` days after this one, before it when `days` is negative.
    func adding(days: Int) -> CalendarDay {
        CalendarDay(gmtStart.addingTimeInterval(TimeInterval(days) * 86_400), in: Self.gregorian)
    }

    /// The day a holiday on this date is observed: the Friday before a Saturday, the Monday after a
    /// Sunday, the day itself otherwise.
    fileprivate var observed: CalendarDay {
        switch weekday {
        case .saturday: adding(days: -1)
        case .sunday: adding(days: 1)
        default: self
        }
    }

    /// The `nth` `weekday` of `month` in `year`, from 1.
    fileprivate init(nth: Int, weekday: Weekday, month: Int, year: Int) {
        let first = CalendarDay(year: year, month: month, day: 1)
        let offset = (weekday.rawValue - first.weekday.rawValue + 7) % 7
        self = first.adding(days: offset + 7 * (nth - 1))
    }

    /// The last `weekday` of `month` in `year`.
    fileprivate init(lastWeekday weekday: Weekday, month: Int, year: Int) {
        let next = month == 12 ? CalendarDay(year: year + 1, month: 1, day: 1) : CalendarDay(year: year, month: month + 1, day: 1)
        let last = next.adding(days: -1)
        let offset = (last.weekday.rawValue - weekday.rawValue + 7) % 7
        self = last.adding(days: -offset)
    }
}
