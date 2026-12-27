import Foundation
import MigraineLog

/// How the card of the entries lost writes when one started, in the person's language and time zone.
struct LostMigraineDates: Sendable {
    /// The language and region the dates are written in.
    let locale: Locale
    /// The calendar the dates are written on.
    let calendar: Calendar
    /// The time zone the dates are written in.
    let timeZone: TimeZone
    // Read as each date is written rather than once, so a card that stays up over New Year's has the year.
    /// What says which year this is.
    let clock: any WallClock

    /// `start` in words: "Tuesday, December 15 at 3:42 PM", with the year when it isn't this one:
    /// "Monday, December 15, 2025 at 3:42 PM".
    func dayAndTime(_ start: Date) -> String {
        var calendar = calendar
        calendar.timeZone = timeZone
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
            .weekday(.wide).month(.wide).day().hour().minute()
        let isThisYear = calendar.isDate(start, equalTo: clock.now, toGranularity: .year)
        return start.formatted(isThisYear ? style : style.year())
    }
}
