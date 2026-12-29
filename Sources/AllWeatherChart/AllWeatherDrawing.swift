import Foundation

/// Everything the chart of all the weather draws but the moment selected: the weather's lines, by the
/// grain the chart's length asks for, the barometer's where it moved differently, with the person's Health data, where each stands on the plot, and
/// the times it spans.
///
/// It is worked out from ``Inputs`` alone, which hold no moment, so a finger moving along the plot needs
/// no other.
package struct AllWeatherDrawing {
    /// The weather's lines as the history was read, whose newest values and words the key gives.
    package let weather: [WeatherSeries]
    /// The times the plot spans, and how the axis writes them.
    package let span: TimelineSpan
    /// What a point of the lines drawn stands for.
    package let grain: LineGrain
    /// What the plot draws and where.
    package let plot: OverlaidPlot
    /// The marks the plot draws of the lines and the Health data, at their heights.
    let content: OverlaidChartContent

    /// What the drawing depends on.
    package struct Inputs: Equatable {
        /// The charts whose weather the plot draws.
        package let charts: PressureCharts
        /// The person's sleep and heart rate variability over the charts' period, or nil without either.
        package let health: HistoryHealth?
        /// When the earliest entry in the period started, of any kind, whatever the filter shows, which
        /// the whole history's span reaches back to.
        package let firstEntry: Date?
        /// The locale, calendar and time zone the numbers and times are written in.
        package let locale: Locale
        package let calendar: Calendar
        package let timeZone: TimeZone

        /// What a drawing is worked out from.
        package init(
            charts: PressureCharts, health: HistoryHealth?, firstEntry: Date?, locale: Locale, calendar: Calendar,
            timeZone: TimeZone
        ) {
            self.charts = charts
            self.health = health
            self.firstEntry = firstEntry
            self.locale = locale
            self.calendar = calendar
            self.timeZone = timeZone
        }
    }

    package init(_ inputs: Inputs) {
        let charts = inputs.charts
        weather = charts.series(in: inputs.locale)
        span = TimelineSpan(
            firstPoint: weather.compactMap(\.segments.first?.first?.time).min(),
            period: charts.period,
            // The forecast's times past the period's while any line has one.
            interval: charts.interval(drawing: weather.contains { !$0.forecast.isEmpty }),
            firstEntry: inputs.firstEntry,
            locale: inputs.locale,
            calendar: inputs.calendar,
            timeZone: inputs.timeZone
        )
        let start = span.domain.lowerBound
        let grain = LineGrain(of: DateInterval(start: start, end: max(charts.interval.end, start)))
        self.grain = grain
        let drawn = weather.map { $0.averaged(by: grain) }
        let widest = Measurement(value: OverlaidPlot.widestScale, unit: UnitPressure.hectopascals)
        plot = OverlaidPlot(
            weather: drawn,
            barometer: drawn.first { $0.quantity == .pressure }.flatMap { charts.barometerSeries(beside: $0, by: grain, in: inputs.locale) },
            widestScale: widest.converted(to: charts.weatherTimeline.unit.dimension).value,
            health: inputs.health?.series(over: charts.period) ?? [],
            domain: span.domain
        )
        content = OverlaidChartContent(plot)
    }
}
