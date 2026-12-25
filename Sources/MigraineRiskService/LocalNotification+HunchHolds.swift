import Foundation
import Hunches
import LocalNotificationsModule
import PressureUnits

extension LocalNotification {
    // The hunch's own conditions, in the person's units, and nothing it might mean (charter N3): it is
    // the person's rule, and the notification only says it holds. An identifier of its own a hunch, so
    // one hunch's notification doesn't replace another's still showing.
    /// The notification that `hunch` holds now, or, when not `now`, within the next hours of the
    /// forecast: "Your hunch holds now" over "Pressure 29.6 inHg or lower · temperature down 20 °F over
    /// 24 h", its thresholds in `pressureUnit` and `temperatureUnit`, its numbers in `locale`.
    static func hunchHolds(
        _ hunch: Hunch,
        now: Bool,
        pressureUnit: PressureUnit,
        temperatureUnit: TemperatureUnit,
        locale: Locale
    ) -> LocalNotification {
        let words = HunchWords(pressureUnit: pressureUnit, temperatureUnit: temperatureUnit, locale: locale)
        return LocalNotification(
            identifier: "hunchHolds:" + hunch.id.uuidString,
            title: now ? "Your hunch holds now" : "Your hunch holds in the forecast",
            body: words.conditions(of: hunch)
        )
    }
}

// Insights writes the same words on each hunch's card, from InsightsFeature, which this module can't
// import (a screen module); duplicated rather than shared, as a module for a few lines of words would
// tie the two together.
/// A hunch's conditions in short words, in the person's units.
struct HunchWords {
    /// The unit pressures are written in.
    let pressureUnit: PressureUnit
    /// The unit temperatures are written in.
    let temperatureUnit: TemperatureUnit
    /// The locale numbers are written in.
    let locale: Locale

    /// Every condition of `hunch`, the first capitalized: "Pressure 29.6 inHg or lower · temperature
    /// down 20 °F over 24 h · humidity up 20 pts over 24 h".
    func conditions(of hunch: Hunch) -> String {
        let joined = hunch.conditions.map(condition).joined(separator: " · ")
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }

    /// One condition: "pressure 29.6 inHg or lower", "temperature down 20 °F over 24 h".
    func condition(_ condition: HunchCondition) -> String {
        let name = switch condition.series {
        case .weatherPressure: "pressure"
        case .barometer: "barometer"
        case .temperature: "temperature"
        case .relativeHumidity: "humidity"
        case .usAirQualityIndex: "air quality index"
        }
        let size = amount(condition)
        guard let hours = condition.measure.hours else {
            let side = condition.direction == .atOrBelow ? "or lower" : "or higher"
            return "\(name) \(size) \(side)"
        }
        let way = condition.direction == .atOrBelow ? "down" : "up"
        return "\(name) \(way) \(size) over \(hours) h"
    }

    /// The threshold of `condition` in the person's unit: "29.6 inHg", "20 °F", "80%", "20 pts", "100".
    private func amount(_ condition: HunchCondition) -> String {
        let threshold = condition.threshold
        let isChange = condition.measure != .level
        switch condition.series {
        case .weatherPressure, .barometer:
            let value = Measurement(value: threshold, unit: UnitPressure.hectopascals).converted(to: pressureUnit.dimension).value
            return "\(number(value, fractionLength: pressureUnit.changeFractionLength)) \(pressureUnit.dimension.symbol)"
        case .temperature:
            switch temperatureUnit {
            case .celsius: return "\(number(threshold, fractionLength: 1)) °C"
            case .fahrenheit: return "\(number(isChange ? threshold * 9 / 5 : threshold * 9 / 5 + 32, fractionLength: 1)) °F"
            }
        case .relativeHumidity:
            return isChange ? "\(number(threshold, fractionLength: 1)) pts" : "\(number(threshold, fractionLength: 1))%"
        case .usAirQualityIndex:
            return number(threshold, fractionLength: 1)
        }
    }

    // Without grouping, as a pressure is written everywhere else: "1002 hPa".
    /// `value` in the locale's digits, with as many decimals as it has, up to `fractionLength`.
    private func number(_ value: Double, fractionLength: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... fractionLength)).grouping(.never).locale(locale))
    }
}
