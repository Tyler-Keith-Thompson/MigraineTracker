import BarometerService
import Foundation
import PressureTimelineModule
import PressureUnits

/// One of the weather's lines on the chart of all the weather: its points over the period with its
/// forecast, its newest value, and the words that name it and say what it holds.
package struct WeatherSeries {
    /// What the line measures.
    package let quantity: Quantity
    /// The line's name as VoiceOver says it: "Weather sea-level pressure", "Relative humidity".
    package let spokenName: String
    /// The line's runs of points, oldest first.
    package let segments: [[TimelinePoint]]
    /// The forecast's points after the line, oldest first, from the line's last point when the
    /// forecast follows on from it; none without a forecast.
    package let forecast: [TimelinePoint]
    /// The line's newest value, or nil while it has no point.
    package let latest: Latest?
    /// How a value is written without its unit, "29.92".
    package let digits: (Double) -> String
    /// How a value is written with its unit: "29.92 inHg", "64%".
    package let written: (Double) -> String
    /// How VoiceOver says a value, with its unit.
    package let spokenValue: (Double) -> String
    /// What VoiceOver says of the series when the period holds nothing of it.
    package let nothingToChart: String

    /// Whether there is anything to draw: a point of the line or of its forecast.
    package var isEmpty: Bool {
        segments.isEmpty && forecast.isEmpty
    }

    /// The lowest and the highest value the line and its forecast hold, or nil while there is none.
    package var extremes: ClosedRange<Double>? {
        let values = (segments.flatMap(\.self) + forecast).map(\.value).filter(\.isFinite)
        guard let low = values.min(), let high = values.max() else { return nil }
        return low ... high
    }

    // By the figures as they are written, so a range that rounds to one figure isn't said twice.
    /// What VoiceOver says the line holds while no moment is selected: "Latest 52 degrees Fahrenheit.
    /// From 40 to 68 degrees Fahrenheit. Then the forecast, from 38 to 52 degrees Fahrenheit.", or
    /// "Only the forecast, from 45 to 48, good."
    package var summary: String {
        let last = segments.last?.last?.time
        // Without the line's last point, which the forecast is only drawn from.
        let ahead = spokenRange(of: forecast.filter { $0.time != last }.map(\.value))
        guard let latest, let range = spokenRange(of: segments.flatMap(\.self).map(\.value)) else {
            return ahead.map { "Only the forecast, \($0)." } ?? ""
        }
        let then = ahead.map { " Then the forecast, \($0)." } ?? ""
        return "Latest \(latest.spoken). \(range.prefix(1).uppercased())\(range.dropFirst()).\(then)"
    }

    /// The span of `values` in words, "from 38 to 52 degrees Fahrenheit", or "at 64 percent" when they
    /// are written alike; nil for none.
    private func spokenRange(of values: [Double]) -> String? {
        guard let low = values.min(), let high = values.max() else { return nil }
        return digits(low) == digits(high) ? "at \(spokenValue(low))" : "from \(digits(low)) to \(spokenValue(high))"
    }
}

extension WeatherSeries {
    /// What a line measures, in the order the key under the chart names them.
    package enum Quantity: CaseIterable, Hashable {
        /// The weather source's sea-level pressure.
        case pressure
        /// The weather source's temperature.
        case temperature
        /// The weather source's relative humidity.
        case humidity
        /// The air quality source's US Air Quality Index.
        case airQuality

        /// The series' name, as the key writes it.
        package var title: String {
            switch self {
            case .pressure: "Pressure"
            case .temperature: "Temperature"
            case .humidity: "Humidity"
            case .airQuality: "Air quality"
            }
        }

        /// Whether `condition` is what the line measures; never for the pressure's.
        package func draws(_ condition: ConditionTimeline.Condition) -> Bool {
            switch (self, condition) {
            case (.temperature, .temperature), (.humidity, .relativeHumidity), (.airQuality, .usAirQualityIndex): true
            default: false
            }
        }
    }

    /// A line's newest value.
    package struct Latest {
        /// The value with its unit, "29.92 inHg".
        package let written: String
        /// The value as VoiceOver says it, "29.92 inches of mercury".
        package let spoken: String
        /// The stretch of time it stands for.
        package let interval: DateInterval
    }
}

extension PressureCharts {
    /// The weather's lines on the chart of all the weather, their numbers written for `locale`: the
    /// sea-level pressure, then each condition in the order of ``conditionTimelines``.
    package func series(in locale: Locale) -> [WeatherSeries] {
        [pressureSeries(in: locale)] + zip([.temperature, .humidity, .airQuality], conditionTimelines).map { quantity, timeline in
            series(of: quantity, timeline, in: locale)
        }
    }

    private func pressureSeries(in locale: Locale) -> WeatherSeries {
        let unit = weatherTimeline.unit
        let style = PressureFormatStyle.pressure(in: unit).locale(locale)
        func formatted(_ value: Double) -> FormattedPressure {
            Measurement(value: value, unit: unit.dimension).formatted(style)
        }
        func written(_ value: Double) -> String {
            let pressure = formatted(value)
            return "\(pressure.digits) \(pressure.symbol)"
        }
        let segments = weatherTimeline.chartPoints(in: unit)
        let last = segments.last?.last
        return WeatherSeries(
            quantity: .pressure,
            spokenName: "Weather sea-level pressure",
            segments: segments,
            forecast: forecastTimeline.chartPoints(in: unit).flatMap(\.self).going(onFrom: last, every: weatherTimeline.bucketWidth),
            latest: last.map { point in
                WeatherSeries.Latest(
                    written: written(point.value),
                    spoken: formatted(point.value).spoken,
                    interval: DateInterval(start: point.time, duration: weatherTimeline.bucketWidth)
                )
            },
            digits: { formatted($0).digits },
            written: written,
            spokenValue: { formatted($0).spoken },
            nothingToChart: "No pressure data for this period yet."
        )
    }

    private func series(of quantity: WeatherSeries.Quantity, _ timeline: ConditionTimeline, in locale: Locale) -> WeatherSeries {
        let condition = timeline.condition
        let last = timeline.chartPoints.last?.last
        let ahead = forecast(continuing: timeline)?.chartPoints.flatMap(\.self) ?? []
        return WeatherSeries(
            quantity: quantity,
            spokenName: condition.spokenName,
            segments: timeline.chartPoints,
            forecast: ahead.going(onFrom: last, every: timeline.bucketWidth),
            latest: last.map { point in
                WeatherSeries.Latest(
                    written: condition.written(point.value, locale: locale),
                    spoken: condition.spoken(point.value, locale: locale),
                    interval: DateInterval(start: point.time, duration: timeline.bucketWidth)
                )
            },
            digits: { condition.digits($0, locale: locale) },
            written: { condition.written($0, locale: locale) },
            spokenValue: { condition.spoken($0, locale: locale) },
            nothingToChart: condition.nothingToChart
        )
    }
}
