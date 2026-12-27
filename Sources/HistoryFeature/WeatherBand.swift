import BarometerService
import Foundation
import PressureTimelineModule
import PressureUnits

/// One band of the chart of all the weather: a line over the period with its forecast, its newest
/// value, and the words that name it and say what it holds.
struct WeatherBand {
    /// What the band draws.
    let quantity: Quantity
    /// The line's name as VoiceOver says it: "Weather sea-level pressure", "Relative humidity".
    let spokenName: String
    /// The line's runs of points, oldest first.
    let segments: [[TimelineChart.Point]]
    /// The forecast's points after the line, oldest first, from the line's last point when the
    /// forecast follows on from it; none without a forecast.
    let forecast: [TimelineChart.Point]
    /// The line's newest value, or nil while it has no point.
    let latest: Latest?
    /// How the vertical axis writes a value.
    let axisLabel: (Double) -> String
    /// How VoiceOver says a value, with its unit.
    let spokenValue: (Double) -> String
    /// What the band says in place of its line when the period holds nothing of it.
    let nothingToChart: String

    /// Whether there is anything to draw: a point of the line or of its forecast.
    var isEmpty: Bool {
        segments.isEmpty && forecast.isEmpty
    }

    /// The lowest and the highest value the line and its forecast hold, or the one they all do; none
    /// while the band is empty.
    var extremes: [Double] {
        let values = (segments.flatMap(\.self) + forecast).map(\.value)
        guard let low = values.min(), let high = values.max() else { return [] }
        return axisLabel(low) == axisLabel(high) ? [low] : [low, high]
    }

    // By the figures as they are written, so a range that rounds to one figure isn't said twice.
    /// What VoiceOver says the band holds while no moment is selected: "Latest 52 degrees Fahrenheit.
    /// From 40 to 68 degrees Fahrenheit. Then the forecast, from 38 to 52 degrees Fahrenheit.", or
    /// "Only the forecast, from 45 to 48, good."
    var summary: String {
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
        return axisLabel(low) == axisLabel(high) ? "at \(spokenValue(low))" : "from \(axisLabel(low)) to \(spokenValue(high))"
    }
}

extension WeatherBand {
    /// What a band draws, in the order the bands stand, top to bottom.
    enum Quantity: CaseIterable, Hashable {
        /// The weather source's sea-level pressure.
        case pressure
        /// The weather source's temperature.
        case temperature
        /// The weather source's relative humidity.
        case humidity
        /// The air quality source's US Air Quality Index.
        case airQuality

        /// The band's name, as its label writes it.
        var title: String {
            switch self {
            case .pressure: "Pressure"
            case .temperature: "Temperature"
            case .humidity: "Humidity"
            case .airQuality: "Air quality"
            }
        }

        /// The accessibility identifier tests find the band by.
        var identifier: String {
            switch self {
            case .pressure: "pressureBand"
            case .temperature: "temperatureBand"
            case .humidity: "humidityBand"
            case .airQuality: "airQualityBand"
            }
        }

        /// Whether `condition` is what the band draws; never for the pressure's.
        func draws(_ condition: ConditionTimeline.Condition) -> Bool {
            switch (self, condition) {
            case (.temperature, .temperature), (.humidity, .relativeHumidity), (.airQuality, .usAirQualityIndex): true
            default: false
            }
        }
    }

    /// A line's newest value.
    struct Latest {
        /// The value with its unit, "29.92 inHg".
        let written: String
        /// The value as VoiceOver says it, "29.92 inches of mercury".
        let spoken: String
        /// The stretch of time it stands for.
        let interval: DateInterval
    }
}

extension PressureCharts {
    /// The bands of all the weather, top to bottom, their numbers written for `locale`: the
    /// sea-level pressure, then each condition in the order of ``conditionTimelines``.
    func bands(in locale: Locale) -> [WeatherBand] {
        [pressureBand(in: locale)] + zip([.temperature, .humidity, .airQuality], conditionTimelines).map { quantity, timeline in
            band(of: quantity, timeline, in: locale)
        }
    }

    private func pressureBand(in locale: Locale) -> WeatherBand {
        let unit = weatherTimeline.unit
        let style = PressureFormatStyle.pressure(in: unit).locale(locale)
        func formatted(_ value: Double) -> FormattedPressure {
            Measurement(value: value, unit: unit.dimension).formatted(style)
        }
        let segments = weatherTimeline.chartPoints(in: unit)
        let last = segments.last?.last
        return WeatherBand(
            quantity: .pressure,
            spokenName: "Weather sea-level pressure",
            segments: segments,
            forecast: forecastTimeline.chartPoints(in: unit).flatMap(\.self).going(onFrom: last, every: weatherTimeline.bucketWidth),
            latest: last.map { point in
                let pressure = formatted(point.value)
                return WeatherBand.Latest(
                    written: "\(pressure.digits) \(pressure.symbol)",
                    spoken: pressure.spoken,
                    interval: DateInterval(start: point.time, duration: weatherTimeline.bucketWidth)
                )
            },
            axisLabel: { formatted($0).digits },
            spokenValue: { formatted($0).spoken },
            nothingToChart: "No pressure data for this period yet."
        )
    }

    private func band(of quantity: WeatherBand.Quantity, _ timeline: ConditionTimeline, in locale: Locale) -> WeatherBand {
        let condition = timeline.condition
        let last = timeline.chartPoints.last?.last
        let ahead = forecast(continuing: timeline)?.chartPoints.flatMap(\.self) ?? []
        return WeatherBand(
            quantity: quantity,
            spokenName: condition.spokenName,
            segments: timeline.chartPoints,
            forecast: ahead.going(onFrom: last, every: timeline.bucketWidth),
            latest: last.map { point in
                WeatherBand.Latest(
                    written: condition.written(point.value, locale: locale),
                    spoken: condition.spoken(point.value, locale: locale),
                    interval: DateInterval(start: point.time, duration: timeline.bucketWidth)
                )
            },
            axisLabel: { condition.digits($0, locale: locale) },
            spokenValue: { condition.spoken($0, locale: locale) },
            nothingToChart: condition.nothingToChart
        )
    }
}
