import Foundation

/// A past time as Siri says it.
package enum SpokenTime {
    /// `date` as told at `now`: "at 3:44 PM" on `now`'s day, "yesterday at 3:44 PM" the day before,
    /// "on December 14 at 3:44 PM" earlier in the year, and with the year before that.
    ///
    /// - Parameters:
    ///   - date: The time to say, no later than `now`.
    ///   - now: The time now, whose day is today.
    ///   - locale: The language and region it is written for.
    ///   - calendar: The calendar and time zone it is told in.
    package static func phrase(_ date: Date, now: Date, locale: Locale, calendar: Calendar) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let time = date.formatted(style.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) {
            return "at \(time)"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday at \(time)"
        }
        let day = style.month(.wide).day()
        let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        return "on \(date.formatted(isThisYear ? day : day.year())) at \(time)"
    }
}
