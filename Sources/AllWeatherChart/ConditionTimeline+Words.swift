import BarometerService
import Foundation
import PressureTimelineModule

// The condition panel's, the callout's and VoiceOver's words for a condition, kept in one place,
// as all three name a condition and write its values alike.
extension ConditionTimeline.Condition {
    /// The condition's name, as a chart's title and a callout's row write it: "Temperature",
    /// "Humidity" or "Air quality".
    package var title: String {
        switch self {
        case .temperature: "Temperature"
        case .relativeHumidity: "Humidity"
        case .usAirQualityIndex: "Air quality"
        }
    }

    /// The condition's name as VoiceOver says it: "Temperature", "Relative humidity" or "US Air
    /// Quality Index".
    package var spokenName: String {
        switch self {
        case .temperature: "Temperature"
        case .relativeHumidity: "Relative humidity"
        case .usAirQualityIndex: "US Air Quality Index"
        }
    }

    /// What the chart's values are, as the line under its title writes it: "Temperature in °F",
    /// "Relative humidity in %" or "US Air Quality Index, 0 to 500, higher is
    /// worse".
    package var unitCaption: String {
        switch self {
        case .temperature(let unit): "\(spokenName) in \(unit.dimension.symbol)"
        case .relativeHumidity: "\(spokenName) in %"
        case .usAirQualityIndex: "\(spokenName), 0 to 500, higher is worse"
        }
    }

    /// Which way the values are worse, as VoiceOver says it before them, or nil where a figure says enough:
    /// "Higher is worse."
    package var spokenDirection: String? {
        switch self {
        case .temperature, .relativeHumidity: nil
        case .usAirQualityIndex: "Higher is worse."
        }
    }

    /// The condition's name as VoiceOver says it for `source`'s value: ``spokenName``, or for the
    /// forecast's, "Forecast temperature", "Forecast relative humidity" or "Forecast US Air Quality
    /// Index".
    package func spokenName(of source: PressureSource) -> String {
        switch (source, self) {
        case (.forecast, .temperature): "Forecast temperature"
        case (.forecast, .relativeHumidity): "Forecast relative humidity"
        case (.forecast, .usAirQualityIndex): "Forecast US Air Quality Index"
        case (.weather, _), (.barometer, _): spokenName
        }
    }

    /// `value`, rounded half away from zero to a whole number and written for `locale` without
    /// grouping separators: "68", "-4", "64".
    package func digits(_ value: Double, locale: Locale) -> String {
        // Plus zero for a value that rounds to zero from below, which would otherwise read "-0".
        let rounded = value.rounded() + 0
        return rounded.formatted(.number.grouping(.never).precision(.fractionLength(0)).locale(locale))
    }

    /// `value` with its unit, as a callout writes it: "68°F", "64%", "64, Moderate".
    package func written(_ value: Double, locale: Locale) -> String {
        switch self {
        case .temperature(let unit): "\(digits(value, locale: locale))\(unit.dimension.symbol)"
        case .relativeHumidity: "\(digits(value, locale: locale))%"
        case .usAirQualityIndex: "\(digits(value, locale: locale)), \(AirQualityCategory(index: value).name)"
        }
    }

    /// `value` with its unit in words, as VoiceOver says it: "68 degrees Fahrenheit", "64 percent",
    /// "64, moderate".
    package func spoken(_ value: Double, locale: Locale) -> String {
        switch self {
        case .temperature(let unit):
            let number = FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.fractionLength(0)).locale(locale)
            return Measurement(value: value.rounded() + 0, unit: unit.dimension)
                .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: number).locale(locale))
        case .relativeHumidity:
            return "\(digits(value, locale: locale)) percent"
        case .usAirQualityIndex:
            return "\(digits(value, locale: locale)), \(AirQualityCategory(index: value).name.lowercased())"
        }
    }

    /// What a panel says in place of a chart when the period holds no value of the condition.
    package var nothingToChart: String {
        switch self {
        case .temperature: "No temperature data for this period yet."
        case .relativeHumidity: "No humidity data for this period yet."
        case .usAirQualityIndex: "No air quality data for this period yet."
        }
    }

    /// The chart's accessibility identifier, which tests find it by.
    package var timelineIdentifier: String {
        switch self {
        case .temperature: "temperatureTimeline"
        case .relativeHumidity: "humidityTimeline"
        case .usAirQualityIndex: "airQualityTimeline"
        }
    }
}
