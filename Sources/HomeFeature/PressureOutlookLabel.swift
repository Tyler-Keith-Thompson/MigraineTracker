import Foundation
import PressureTrend
import PressureUnits

// The size without its unit: the phrase follows the trend's change on one line, which names the unit
// just before it, and the line has to fit an iPhone SE's width.
/// What the home screen shows and speaks for the forecast's day ahead: how far the pressure rises or
/// falls and by when, in the person's unit and the screen's time, or that it stays steady.
struct PressureOutlookLabel: Equatable {
    /// The day ahead as the trend's line ends: "falling 0.20 by 6:00 PM tomorrow", "rising 4.0 by
    /// 9:00 AM today", "steady for the next day".
    let phrase: String
    /// The same as one sentence for VoiceOver, saying it is the forecast: "Forecast: pressure falling
    /// 0.20 inches of mercury by 6:00 PM tomorrow".
    let accessibilityLabel: String

    // Today and tomorrow by the day of now, by the clock the screen logs migraines by: the outlook's
    // hours are after now and no more than a day after it, so each falls on its day or the next, and
    // the words need no date. Rejected: the day of the newest weather reading, which can be the
    // hour before midnight's (an estimate up to 15 minutes old, or a forecast held until the next
    // reading), so "tomorrow" named a time already today; a relative style ("in 18 hours"), which
    // a person has to add up.
    /// The label for `outlook` as of `now`, its size in `unit` and its time written for `locale`,
    /// `calendar` and `timeZone`.
    ///
    /// - Parameters:
    ///   - outlook: The forecast's day ahead.
    ///   - now: The time now, whose day is "today".
    ///   - unit: The unit the size is written in.
    ///   - locale: The language and region the numbers and the time are written for.
    ///   - calendar: The calendar the days are counted in.
    ///   - timeZone: The time zone the time is shown in.
    init(_ outlook: PressureOutlook, now: Date, in unit: PressureUnit, locale: Locale, calendar: Calendar, timeZone: TimeZone) {
        switch outlook {
        case .steady:
            phrase = "steady for the next day"
            accessibilityLabel = "Forecast: pressure steady for the next day"
        case .rising(let change), .falling(let change):
            let way = if case .rising = outlook { "rising" } else { "falling" }
            let rounded = unit.roundedChange(change.size)
            let number = FloatingPointFormatStyle<Double>.number
                .grouping(.never)
                .precision(.fractionLength(unit.changeFractionLength))
                .locale(locale)
            let spoken = rounded.formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
            let when = Self.when(change.time, now: now, locale: locale, calendar: calendar, timeZone: timeZone)
            phrase = "\(way) \(rounded.value.formatted(number)) by \(when)"
            accessibilityLabel = "Forecast: pressure \(way) \(spoken) by \(when)"
        }
    }

    /// `time` as the screen says it: "6:00 PM today" on `now`'s day, else "6:00 PM tomorrow".
    private static func when(_ time: Date, now: Date, locale: Locale, calendar: Calendar, timeZone: TimeZone) -> String {
        var calendar = calendar
        calendar.timeZone = timeZone
        let hour = time.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone))
        return calendar.isDate(time, inSameDayAs: now) ? "\(hour) today" : "\(hour) tomorrow"
    }
}
