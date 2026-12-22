import Foundation
import Hunches
import PressureUnits

// A hunch is kept in fixed units (hectopascals, degrees Celsius, points, the index) and shown and
// typed in the person's: converted here, where it is typed and where it is shown, so nothing else
// meets a unit. A temperature's level converts with its offset (0 °C is 32 °F), its change without
// (a change of 5 °C is one of 9 °F).
extension InsightUnits {
    /// A threshold of `series`' `measure` typed as `shown`, in the person's unit, in the hunch's own
    /// unit.
    func hunchThreshold(fromShown shown: Double, series: HunchCondition.Series, measure: HunchCondition.Measure) -> Double {
        switch series {
        case .weatherPressure, .barometer:
            Measurement(value: shown, unit: pressureUnit.dimension).converted(to: .hectopascals).value
        case .temperature where temperatureUnit == .fahrenheit:
            measure == .level ? (shown - 32) * 5 / 9 : shown * 5 / 9
        case .temperature, .relativeHumidity, .usAirQualityIndex:
            shown
        }
    }

    /// A threshold of `series`' `measure` kept as `threshold`, in the hunch's own unit, in the
    /// person's.
    func shownThreshold(_ threshold: Double, series: HunchCondition.Series, measure: HunchCondition.Measure) -> Double {
        switch series {
        case .weatherPressure, .barometer:
            Measurement(value: threshold, unit: UnitPressure.hectopascals).converted(to: pressureUnit.dimension).value
        case .temperature where temperatureUnit == .fahrenheit:
            measure == .level ? threshold * 9 / 5 + 32 : threshold * 9 / 5
        case .temperature, .relativeHumidity, .usAirQualityIndex:
            threshold
        }
    }

    /// A threshold of `series` in the person's unit as it is typed and shown, without grouping:
    /// "29.6", "1002.4", "20".
    func thresholdDigits(_ shown: Double, series: HunchCondition.Series) -> String {
        shown.formatted(.number.precision(.fractionLength(0 ... thresholdFractionLength(series))).grouping(.never).locale(locale))
    }

    // Read character by character rather than through Foundation's number parsing, which stops at the
    // first character it can't read and so takes "29.6.1" or "29.6 low" for 29.6: what was typed is
    // a number only when all of it is. Any script's digits count, as the decimal pad types the
    // locale's. Only the locale's decimal separator: in German "1.013" is a thousand and thirteen,
    // which a "." read as a decimal point would keep as about 1.
    /// The number `text` holds, written with the locale's decimal separator and any script's digits,
    /// or `nil` when any of it is something else, a grouping separator or another decimal point
    /// included.
    func typedNumber(_ text: String) -> Double? {
        var ascii = ""
        for character in text.trimmingCharacters(in: .whitespaces) {
            if let digit = character.wholeNumberValue, (0 ... 9).contains(digit) {
                ascii += String(digit)
            } else if String(character) == decimalSeparator {
                ascii += "."
            } else if character == "-" || character == "\u{2212}" {
                ascii += "-"
            } else {
                return nil
            }
        }
        return Double(ascii).flatMap { $0.isFinite ? $0 : nil }
    }

    /// The separator the locale writes decimals with: "." in English, "," in German.
    var decimalSeparator: String {
        locale.decimalSeparator ?? "."
    }

    /// Whether `text` holds the locale's grouping separator, or a "." where the locale writes decimals
    /// with another separator: a number typed as another locale writes it.
    func holdsForeignSeparator(_ text: String) -> Bool {
        let foreign = [locale.groupingSeparator, decimalSeparator == "." ? nil : "."].compactMap(\.self).filter { !$0.isEmpty }
        return foreign.contains { text.contains($0) }
    }

    /// The symbol a threshold of `series`' `measure` is written with: "inHg", "°F", "%", "pts", or
    /// none for the index.
    func thresholdSymbol(series: HunchCondition.Series, measure: HunchCondition.Measure) -> String {
        switch series {
        case .weatherPressure, .barometer: pressureUnit.dimension.symbol
        case .temperature: temperatureUnit == .fahrenheit ? "°F" : "°C"
        case .relativeHumidity: measure == .level ? "%" : "pts"
        case .usAirQualityIndex: ""
        }
    }

    /// The unit a threshold of `series`' `measure` is in, as VoiceOver says it: "inches of mercury",
    /// "degrees Fahrenheit", "percent", "points", or none for the index.
    func spokenThresholdUnit(series: HunchCondition.Series, measure: HunchCondition.Measure) -> String {
        switch series {
        case .weatherPressure, .barometer: pressureUnit == .inchesOfMercury ? "inches of mercury" : "hectopascals"
        case .temperature: temperatureUnit == .fahrenheit ? "degrees Fahrenheit" : "degrees Celsius"
        case .relativeHumidity: measure == .level ? "percent" : "points"
        case .usAirQualityIndex: ""
        }
    }

    // A step a large button can take a few times to reach most thresholds a person means, and
    // fine enough not to skip one: a twentieth of an inch of mercury is about 1.7 hectopascals.
    /// How far one tap of − or + moves a threshold of `series`' `measure`, in the person's unit.
    func thresholdStep(series: HunchCondition.Series, measure: HunchCondition.Measure) -> Double {
        switch series {
        case .weatherPressure, .barometer: pressureUnit == .inchesOfMercury ? 0.05 : 1
        case .temperature: 1
        case .relativeHumidity: 5
        case .usAirQualityIndex: measure == .level ? 10 : 5
        }
    }

    // Typical of what a person would write, so the first number shown is one to adjust rather than
    // to replace: a low pressure, a cold day, a damp one, an unhealthy air, and changes a person
    // feels.
    /// The threshold a condition on `series`' `measure` starts at, in the person's unit.
    func startingThreshold(series: HunchCondition.Series, measure: HunchCondition.Measure) -> Double {
        let canonical: Double = switch (series, measure == .level) {
        case (.weatherPressure, true): Measurement(value: 29.8, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
        case (.barometer, true): Measurement(value: 29.0, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
        case (.weatherPressure, false), (.barometer, false):
            Measurement(value: 0.1, unit: UnitPressure.inchesOfMercury).converted(to: .hectopascals).value
        case (.temperature, true): 0
        case (.temperature, false): 5
        case (.relativeHumidity, true): 80
        case (.relativeHumidity, false): 20
        case (.usAirQualityIndex, true): 100
        case (.usAirQualityIndex, false): 50
        }
        let shown = shownThreshold(canonical, series: series, measure: measure)
        // Rounded to the step, so stepping lands on round numbers.
        let step = thresholdStep(series: series, measure: measure)
        return (shown / step).rounded() * step
    }

    /// How many decimals a threshold of `series` shows, at most: the pressure's change precision, one
    /// for the rest.
    private func thresholdFractionLength(_ series: HunchCondition.Series) -> Int {
        switch series {
        case .weatherPressure, .barometer: pressureUnit.changeFractionLength
        case .temperature, .relativeHumidity, .usAirQualityIndex: 1
        }
    }
}
