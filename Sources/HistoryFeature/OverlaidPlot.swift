import Foundation

/// Where everything on the chart of all the weather stands: each series fitted to a span of the one
/// plot's height, which runs from 0 at its foot to 1 at the weather's highest.
///
/// Each weather line runs from its own lowest value, at the foot of its span, to its own highest, at the
/// top, so the lines' shapes compare whatever their units. Sleep stands on the plot's foot, a bar as tall
/// as its hours from zero, and the heart rate variability over it.
struct OverlaidPlot {
    /// The weather's lines, those with nothing in the period included.
    let weather: [WeatherSeries]
    /// The person's Health data; none while there is none to draw.
    let health: [HealthSeries]
    /// The times the plot spans.
    let domain: ClosedRange<Date>
    // Kept rather than looked for at each height, of which a line asks for hundreds.
    private let seriesExtremes: [OverlaidSeries: ClosedRange<Double>]

    /// The plot of `weather` and `health` over `domain`.
    init(weather: [WeatherSeries], health: [HealthSeries], domain: ClosedRange<Date>) {
        self.weather = weather
        self.health = health
        self.domain = domain
        let extremes = weather.map { (OverlaidSeries.weather($0.quantity), $0.extremes) } + health.map { (.health($0.quantity), $0.extremes) }
        seriesExtremes = extremes.reduce(into: [:]) { $0[$1.0] = $1.1 }
    }

    // Room over the highest for the word "Forecast" and a high's own figure.
    /// The heights the plot spans.
    static let heights: ClosedRange<Double> = 0 ... 1.12

    /// The series with something to draw, in the order the key names them.
    var drawn: [OverlaidSeries] {
        weather.filter { !$0.isEmpty }.map { .weather($0.quantity) } + health.map { .health($0.quantity) }
    }

    /// The span of the plot's height `series` is fitted to.
    func span(of series: OverlaidSeries) -> ClosedRange<Double> {
        switch series {
        case .health(.sleep): 0 ... 0.17
        case .health(.heartRateVariability): 0.21 ... 0.28
        // Clear of the levels, which would read as parts of a line crossing them; down to the plot's
        // foot, but for a margin, once nothing stands there.
        case .weather: health.isEmpty ? 0.06 ... 1 : 0.33 ... 1
        }
    }

    /// The values `series` runs between, or nil while it has none.
    func extremes(of series: OverlaidSeries) -> ClosedRange<Double>? {
        seriesExtremes[series]
    }

    /// How high `value` of `series` stands, from 0 to 1; halfway up its span for a series whose values
    /// are all one.
    func height(of value: Double, in series: OverlaidSeries) -> Double {
        let span = span(of: series)
        guard let extremes = extremes(of: series), extremes.upperBound > extremes.lowerBound else {
            return (span.lowerBound + span.upperBound) / 2
        }
        let share = (value - extremes.lowerBound) / (extremes.upperBound - extremes.lowerBound)
        return span.lowerBound + share * (span.upperBound - span.lowerBound)
    }

    /// A weather line's points at their heights.
    func fitted(_ points: [TimelineChart.Point], of quantity: WeatherSeries.Quantity) -> [TimelineChart.Point] {
        points.map { TimelineChart.Point(time: $0.time, value: height(of: $0.value, in: .weather(quantity))) }
    }

    /// How high each series drawn ends: its forecast's last point, else its line's, or its last bar or
    /// level.
    var ends: [OverlaidSeries: Double] {
        let lines = weather.compactMap { series -> (OverlaidSeries, Double)? in
            guard let last = series.forecast.last ?? series.segments.last?.last else { return nil }
            return (.weather(series.quantity), height(of: last.value, in: .weather(series.quantity)))
        }
        let marks = health.compactMap { series -> (OverlaidSeries, Double)? in
            guard let last = series.marks.last else { return nil }
            return (.health(series.quantity), height(of: last.value, in: .health(series.quantity)))
        }
        return Dictionary(uniqueKeysWithValues: lines + marks)
    }

    /// Where the weather's lines cross the moment at `time`: how high each stands there, between the two
    /// points either side of it; none of a line that has a gap there.
    func crossings(at time: Date) -> [OverlaidSeries: Double] {
        let crossings = weather.compactMap { series -> (OverlaidSeries, Double)? in
            guard let value = (series.segments + [series.forecast]).lazy.compactMap({ $0.value(at: time) }).first else { return nil }
            return (.weather(series.quantity), height(of: value, in: .weather(series.quantity)))
        }
        return Dictionary(uniqueKeysWithValues: crossings)
    }
}

extension [TimelineChart.Point] {
    /// The value of the line through these points, oldest first, at `time`, or nil outside them.
    fileprivate func value(at time: Date) -> Double? {
        guard let after = firstIndex(where: { $0.time >= time }) else { return nil }
        if self[after].time == time { return self[after].value }
        guard after > startIndex else { return nil }
        let (from, to) = (self[after - 1], self[after])
        let share = time.timeIntervalSince(from.time) / to.time.timeIntervalSince(from.time)
        return from.value + share * (to.value - from.value)
    }
}
