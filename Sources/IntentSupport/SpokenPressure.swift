import Foundation
import PressureTrend
import PressureUnits

// Written for the ear, so apart from the screens' labels: those say "-1.5 hPa in 3 h" beside an arrow,
// which spoken alone leaves out the direction. They share the rounding and the unit's words, through
// PressureUnits.
/// The air pressure and its trend as Siri says them, on the iPhone and on the watch, in the person's unit.
package struct SpokenPressure {
    /// The unit pressures are said in.
    package let unit: PressureUnit
    /// The language and region numbers are written for.
    package let locale: Locale

    /// The words for pressures in `unit`, written for `locale`.
    package init(unit: PressureUnit, locale: Locale) {
        self.unit = unit
        self.locale = locale
    }

    /// The pressure and its trend: "The pressure is 29.92 inches of mercury and falling, down 0.05 inches
    /// of mercury in 3 hours.", in the past and after its age once it is old (``WeatherAge``).
    ///
    /// - Parameters:
    ///   - pressure: The newest weather's pressure.
    ///   - timestamp: The time it was for.
    ///   - threeHourChange: The change over the three hours before it, or `nil` when it isn't known.
    ///   - now: The time now.
    package func sentence(
        _ pressure: Measurement<UnitPressure>,
        at timestamp: Date,
        threeHourChange: Measurement<UnitPressure>?,
        now: Date
    ) -> String {
        let age = WeatherAge.sentence(timestamp, now: now)
        let opening = "The pressure \(age == nil ? "is" : "was") \(words(pressure))"
        let answer = trend(threeHourChange).map { "\(opening) and \($0)." }
            ?? "\(opening). There isn't enough weather from the 3 hours before it to tell the trend."
        return [age, answer].compactMap(\.self).joined(separator: " ")
    }

    /// `pressure` in words: "29.92 inches of mercury".
    package func words(_ pressure: Measurement<UnitPressure>) -> String {
        pressure.formatted(.pressure(in: unit).locale(locale)).spoken
    }

    /// How far `change` goes, without its sign: "0.05 inches of mercury".
    package func size(_ change: Measurement<UnitPressure>) -> String {
        let rounded = unit.roundedChange(change)
        let number = FloatingPointFormatStyle<Double>.number
            .grouping(.never)
            .precision(.fractionLength(unit.changeFractionLength))
            .locale(locale)
        return Measurement(value: abs(rounded.value), unit: rounded.unit)
            .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
    }

    /// The trend and the change, or `nil` when `change` isn't known: "falling fast, down 2.4 hectopascals
    /// in 3 hours".
    private func trend(_ change: Measurement<UnitPressure>?) -> String? {
        guard let change else { return nil }
        let rounded = unit.roundedChange(change).value
        let moved = rounded == 0 ? "with no change" : "\(rounded < 0 ? "down" : "up") \(size(change))"
        let trend = PressureTendency.Trend(threeHourChange: change.converted(to: .hectopascals).value)
        return name(of: trend).map { "\($0), \(moved) in 3 hours" }
    }

    private func name(of trend: PressureTendency.Trend) -> String? {
        switch trend {
        case .rising: "rising"
        case .steady: "steady"
        case .falling: "falling"
        case .fallingFast: "falling fast"
        case .unknown: nil
        }
    }
}
