import AllWeatherChart
import Foundation
import PressureTimelineModule
import PressureUnits

// An enum rather than two closures, which can't be compared, so a chart can tell that it draws the same.
/// How a history line's values are written on its axis and said.
enum TimelineValueStyle: Equatable {
    /// A pressure in `unit`, for the locale.
    case pressure(PressureUnit, Locale)
    /// A weather condition's or the air's value, for the locale.
    case condition(ConditionTimeline.Condition, Locale)

    /// `value` without its unit, as the axis writes it: "29.92", "68".
    func digits(_ value: Double) -> String {
        switch self {
        case .pressure(let unit, let locale): Self.pressure(value, in: unit, locale).digits
        case .condition(let condition, let locale): condition.digits(value, locale: locale)
        }
    }

    /// `value` with its unit in words: "29.92 inches of mercury", "68 degrees Fahrenheit".
    func spoken(_ value: Double) -> String {
        switch self {
        case .pressure(let unit, let locale): Self.pressure(value, in: unit, locale).spoken
        case .condition(let condition, let locale): condition.spoken(value, locale: locale)
        }
    }

    private static func pressure(_ value: Double, in unit: PressureUnit, _ locale: Locale) -> FormattedPressure {
        Measurement(value: value, unit: unit.dimension).formatted(.pressure(in: unit).locale(locale))
    }
}
