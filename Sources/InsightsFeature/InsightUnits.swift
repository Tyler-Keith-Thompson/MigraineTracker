import Foundation
import PressureUnits

// The wind, the rain and the height follow the temperature's unit rather than a preference of
// their own: a person who reads Fahrenheit reads miles an hour, inches and feet, as the United
// States measures, and one who reads Celsius the metric units. A third preference for units the
// screen writes only as thresholds would cost more than it gives.
/// The units the insights screen writes a threshold in: the person's pressure and temperature
/// units, the customary or metric units for the rest by the temperature's, and the locale's digits;
/// and the person's calendar, which it writes a day in.
struct InsightUnits: Hashable, Sendable {
    /// The unit pressures show in.
    let pressureUnit: PressureUnit
    /// The unit temperatures show in, which picks customary or metric units for the rest.
    let temperatureUnit: TemperatureUnit
    /// The locale numbers and days are written in.
    let locale: Locale
    /// The calendar, and its time zone, days are written in.
    let calendar: Calendar

    /// A pressure change of `hectopascals`, at the precision a change shows in: "6 hPa", "0.18 inHg".
    func pressure(_ hectopascals: Double) -> String {
        let converted = Measurement(value: hectopascals, unit: UnitPressure.hectopascals).converted(to: pressureUnit.dimension)
        return "\(number(converted.value, fractionLength: pressureUnit.changeFractionLength)) \(pressureUnit.dimension.symbol)"
    }

    // A change of temperature, not a temperature: 5 degrees Celsius of change are 9 of Fahrenheit,
    // where converting 5 °C as a temperature would give 41.
    /// A temperature change of `celsius` degrees, with up to `fractionLength` decimals: "5 °C",
    /// "9 °F".
    func temperatureChange(_ celsius: Double, fractionLength: Int = 1) -> String {
        switch temperatureUnit {
        case .celsius: "\(number(celsius, fractionLength: fractionLength)) °C"
        case .fahrenheit: "\(number(celsius * 9 / 5, fractionLength: fractionLength)) °F"
        }
    }

    /// A pressure of `hectopascals`, at the precision the person's unit shows a pressure in: "29.65
    /// inHg", "1004 hPa".
    func pressureLevel(_ hectopascals: Double) -> String {
        let formatted = Measurement(value: hectopascals, unit: UnitPressure.hectopascals)
            .formatted(PressureFormatStyle(unit: pressureUnit, locale: locale))
        return "\(formatted.digits) \(formatted.symbol)"
    }

    /// A change in relative humidity of `points` percentage points, to the whole point: "25 points".
    func humidityChange(_ points: Double) -> String {
        let whole = number(points, fractionLength: 0)
        return whole == "1" ? "1 point" : "\(whole) points"
    }

    /// The time of day of `date`: "10:00 PM".
    func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute())
    }

    /// The hour of the day `date` falls in, in the calendar's time zone, from 0 to 23.
    func hourOfDay(_ date: Date) -> Int {
        calendar.dateComponents(in: calendar.timeZone, from: date).hour ?? 0
    }

    /// A speed of `kilometersPerHour`, to the whole unit: "20 km/h", "12 mph".
    func speed(_ kilometersPerHour: Double) -> String {
        let speed = Measurement(value: kilometersPerHour, unit: UnitSpeed.kilometersPerHour)
        return switch temperatureUnit {
        case .celsius: "\(number(speed.value, fractionLength: 0)) km/h"
        case .fahrenheit: "\(number(speed.converted(to: .milesPerHour).value, fractionLength: 0)) mph"
        }
    }

    /// A depth of rain of `millimeters`: "10 mm", "0.4 in".
    func rain(_ millimeters: Double) -> String {
        let depth = Measurement(value: millimeters, unit: UnitLength.millimeters)
        return switch temperatureUnit {
        case .celsius: "\(number(depth.value, fractionLength: 0)) mm"
        case .fahrenheit: "\(number(depth.converted(to: .inches).value, fractionLength: 1)) in"
        }
    }

    /// A height of `meters`, to the ten: "500 m", "1,640 ft".
    func height(_ meters: Double) -> String {
        let height = Measurement(value: meters, unit: UnitLength.meters)
        return switch temperatureUnit {
        case .celsius: "\(number(height.value, fractionLength: 0)) m"
        case .fahrenheit: "\(number((height.converted(to: .feet).value / 10).rounded() * 10, fractionLength: 0)) ft"
        }
    }

    /// The day of `date`, its month short: "Dec 27".
    func day(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day())
    }

    /// `value` in the locale's digits, with as many decimals as it has, up to `fractionLength`.
    func number(_ value: Double, fractionLength: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... fractionLength)).locale(locale))
    }
}

extension InsightUnits {
    /// The hour of the day of `date`, without minutes: "9 PM".
    func clockHour(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour())
    }
}
