import Foundation
import PressureTimelineModule

// The condition panel's, the readout's and VoiceOver's words for a condition, kept in one place,
// as all three name a condition and write its values alike.
extension ConditionTimeline.Condition {
    /// The condition's name, as a chart's title and a readout's row write it: "Temperature" or
    /// "Humidity".
    var title: String {
        switch self {
        case .temperature: "Temperature"
        case .relativeHumidity: "Humidity"
        }
    }

    /// The condition's name as VoiceOver says it: "Temperature" or "Relative humidity".
    var spokenName: String {
        switch self {
        case .temperature: "Temperature"
        case .relativeHumidity: "Relative humidity"
        }
    }

    /// The symbol of the unit the condition's values are in: "°F", "°C" or "%".
    var symbol: String {
        switch self {
        case .temperature(let unit): unit.dimension.symbol
        case .relativeHumidity: "%"
        }
    }

    /// `value`, rounded half away from zero to a whole number and written for `locale` without
    /// grouping separators: "68", "-4", "64".
    func digits(_ value: Double, locale: Locale) -> String {
        // Plus zero for a value that rounds to zero from below, which would otherwise read "-0".
        let rounded = value.rounded() + 0
        return rounded.formatted(.number.grouping(.never).precision(.fractionLength(0)).locale(locale))
    }

    /// `value` with its unit, as a readout writes it: "68°F", "64%".
    func written(_ value: Double, locale: Locale) -> String {
        "\(digits(value, locale: locale))\(symbol)"
    }

    /// `value` with its unit in words, as VoiceOver says it: "68 degrees Fahrenheit", "64 percent".
    func spoken(_ value: Double, locale: Locale) -> String {
        switch self {
        case .temperature(let unit):
            let number = FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.fractionLength(0)).locale(locale)
            return Measurement(value: value.rounded() + 0, unit: unit.dimension)
                .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
        case .relativeHumidity:
            return "\(digits(value, locale: locale)) percent"
        }
    }

    /// What a panel says in place of a chart when the period holds no value of the condition.
    var nothingToChart: String {
        switch self {
        case .temperature: "No temperature data for this period yet."
        case .relativeHumidity: "No humidity data for this period yet."
        }
    }

    /// The chart's accessibility identifier, which tests find it by.
    var timelineIdentifier: String {
        switch self {
        case .temperature: "temperatureTimeline"
        case .relativeHumidity: "humidityTimeline"
        }
    }
}
