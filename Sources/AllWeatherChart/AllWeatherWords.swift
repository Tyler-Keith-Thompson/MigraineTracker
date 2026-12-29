import Foundation
import PressureTimelineModule

/// What the chart of all the weather says: when its values are from, each series' value in the key, its
/// lowest and highest on the plot, and the whole plot for VoiceOver, at the moment selected or, while none
/// is, the newest.
package struct AllWeatherWords {
    /// What the chart draws.
    package let drawing: AllWeatherDrawing
    /// The entries it marks.
    package let marks: PainMarks
    /// How the numbers and times are written and said.
    package let formatter: MomentFormatter
    /// The moment selected, or nil while none is.
    package let selected: PressureMoment?

    /// The words of `drawing`, given each of these.
    package init(drawing: AllWeatherDrawing, marks: PainMarks, formatter: MomentFormatter, selected: PressureMoment?) {
        self.drawing = drawing
        self.marks = marks
        self.formatter = formatter
        self.selected = selected
    }

    // The forecast said here once, over every value in the key.
    /// When the values in the key are from, beside the title: "Latest: Dec 15, 3:00 – 4:00 PM", the moment
    /// selected, or "Forecast: Dec 16, 3:00 – 4:00 PM"; nil while there is none.
    package var time: String? {
        selected.map { $0.isForecast ? "Forecast: \(formatter.compactTime(of: $0))" : formatter.compactTime(of: $0) }
            ?? newest.map { "Latest: \(formatter.compactTime(of: $0))" }
    }

    /// The hour of the newest value among the lines, or nil when none has one.
    private var newest: DateInterval? {
        drawing.weather.compactMap(\.latest?.interval).max { $0.end < $1.end }
    }
}

// The key's entries.
extension AllWeatherWords {
    /// The key's entries, a line each and then the Health data.
    package var entries: [SeriesKey.Entry] {
        let plot = drawing.plot
        let newest = newest
        let lines = drawing.weather.flatMap { series in
            [entry(series, newest: newest)]
                + (series.quantity == .pressure ? plot.barometer.map { [entry($0, newest: newest)] } ?? [] : [])
        }
        return lines + plot.health.map { series in
            SeriesKey.Entry(
                series: .health(series.quantity),
                value: formatter.value(of: series, at: selected),
                time: formatter.time(of: series, at: selected),
                usual: formatter.usual(of: series, at: selected),
                spoken: selected.map { formatter.spoken(series, at: $0) } ?? formatter.summary(of: series),
                isDrawn: true
            )
        }
    }

    private func entry(_ series: WeatherSeries, newest: DateInterval?) -> SeriesKey.Entry {
        SeriesKey.Entry(
            series: .weather(series.quantity),
            value: series.isEmpty ? "No data" : value(of: series),
            time: olderTime(of: series, than: newest),
            spoken: series.isEmpty ? series.nothingToChart : selected.map { formatter.spoken(series.quantity, at: $0) } ?? series.summary,
            isDrawn: !series.isEmpty
        )
    }

    // Dated only when it is from before the hour the header names: its points are minutes apart, so one
    // of that hour ends before the hour does.
    private func entry(_ barometer: BarometerSeries, newest: DateInterval?) -> SeriesKey.Entry {
        let latest = barometer.latest.interval
        let isOlder = selected == nil && newest.map { latest.end <= $0.start } ?? false
        return SeriesKey.Entry(
            series: .barometer,
            value: selected.map(formatter.barometerValue(at:)) ?? barometer.latest.written,
            time: isOlder ? formatter.compactTime(of: latest) : nil,
            spoken: selected.map(formatter.spokenBarometer(at:)) ?? barometer.summary,
            isDrawn: true
        )
    }

    /// The series' value at the moment selected, or its newest while none is.
    private func value(of series: WeatherSeries) -> String {
        selected.map { formatter.value(of: series.quantity, at: $0) } ?? series.latest?.written ?? "No reading"
    }

    // The air's newest hour can come before the weather's, and a value under a later hour's heading
    // would pass for that hour's. By when each ends: over the whole history one line's moments can be
    // longer than another's, so of two that hold the same hour one starts first.
    /// When the series' newest value was, while no moment is selected and it is older than `newest`,
    /// the one the header names; nil otherwise.
    private func olderTime(of series: WeatherSeries, than newest: DateInterval?) -> String? {
        guard selected == nil, let latest = series.latest, let newest, latest.interval.end < newest.end else { return nil }
        return formatter.compactTime(of: latest.interval)
    }
}

// What the plot writes and says.
extension AllWeatherWords {
    /// The lowest and highest of `series` in words, or nil while it has none.
    func extremes(of series: OverlaidSeries) -> OverlaidChartOverlay.Extremes? {
        let plot = drawing.plot
        return plot.extremes(of: series).map { extremes in
            func written(_ value: Double) -> String {
                switch series {
                case .weather(let quantity): plot.weather.first { $0.quantity == quantity }?.written(value) ?? ""
                case .barometer: plot.barometer?.written(value) ?? ""
                case .health(let quantity): quantity.written(value, locale: formatter.locale)
                }
            }
            // No figure for the foot of the sleep's bars, which is no night's.
            let low = series == .health(.sleep) ? nil : "Low \(written(extremes.lowerBound))"
            return OverlaidChartOverlay.Extremes(low: low, high: "High \(written(extremes.upperBound))")
        }
    }

    // At rest the newest values alone: each series' whole summary is its entry's in the key, and all of
    // them in a row would take a minute to hear.
    /// What VoiceOver says of the plot: the moment selected with every value in it, or each series'
    /// newest value, and what is marked.
    package var spoken: String {
        let plot = drawing.plot
        if let selected { return formatter.spokenWeather(selected, showsBarometer: plot.barometer != nil, health: plot.health) }
        let weather = plot.weather.compactMap { series in series.latest.map { "\(series.spokenName) \($0.spoken)." } }
        let barometer = plot.barometer.map { ["\(formatter.spokenBarometer) \($0.latest.spoken). It moved differently from the weather."] } ?? []
        let health = plot.health.compactMap { series in
            series.marks.last.map { "\(series.quantity.title) \(series.quantity.spoken($0.value, locale: formatter.locale))." }
        }
        let forecast = plot.weather.allSatisfy(\.forecast.isEmpty) ? [] : ["Then the forecast."]
        return (["Latest:"] + weather + barometer + health + forecast + [marks.spoken(in: formatter.locale)]).joined(separator: " ")
    }
}
