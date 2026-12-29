import Foundation

/// Where everything on the chart of all the weather stands: each series fitted to a span of the one
/// plot's height, which runs from 0 at its foot to 1 at the weather's highest.
///
/// Each weather line runs from its own lowest value, at the foot of its span, to its own highest, at the
/// top, so the lines' shapes compare whatever their units. Sleep stands on the plot's foot, a bar as tall
/// as its hours from zero, and the heart rate variability over it.
///
/// The barometer's line, while there is one, is on the pressure's scale, which opens as far as
/// ``scale(of:holding:widest:)`` says to hold it.
struct OverlaidPlot {
    /// The weather's lines, those with nothing in the period included.
    let weather: [WeatherSeries]
    /// The barometer's line, or nil while it moves as the weather does.
    let barometer: BarometerSeries?
    /// The person's Health data; none while there is none to draw.
    let health: [HealthSeries]
    /// The times the plot spans.
    let domain: ClosedRange<Date>
    // Kept rather than looked for at each height, of which a line asks for hundreds.
    private let seriesExtremes: [OverlaidSeries: ClosedRange<Double>]
    /// The values at the foot and the top of each kind of Health data's span.
    private let healthScales: [HealthSeries.Quantity: ClosedRange<Double>]
    /// The values at the foot and the top of the pressure's span.
    private let pressureScale: ClosedRange<Double>?
    // Kept too, as the moment's dots ask for it at every one a finger crosses.
    /// The runs of the barometer's line at their heights, cut where they leave the pressure's span.
    private(set) var barometerHeights: [[TimelineChart.Point]] = []

    /// The plot of `weather`, `barometer` and `health` over `domain`, the pressure's scale opening to
    /// `widestScale` at most, in its unit, or to twice the pressure's own span.
    init(
        weather: [WeatherSeries],
        barometer: BarometerSeries? = nil,
        widestScale: Double = OverlaidPlot.widestScale,
        health: [HealthSeries],
        domain: ClosedRange<Date>
    ) {
        self.weather = weather
        self.barometer = barometer
        self.health = health
        self.domain = domain
        let extremes = weather.map { (OverlaidSeries.weather($0.quantity), $0.extremes) } + health.map { (.health($0.quantity), $0.extremes) }
            + [(.barometer, barometer?.readings)]
        let seriesExtremes = extremes.reduce(into: [OverlaidSeries: ClosedRange<Double>]()) { $0[$1.0] = $1.1 }
        self.seriesExtremes = seriesExtremes
        healthScales = health.reduce(into: [:]) { $0[$1.quantity] = $1.scale }
        pressureScale = seriesExtremes[.weather(.pressure)].map { pressure in
            barometer?.extremes.map { Self.scale(of: pressure, holding: $0, widest: widestScale) } ?? pressure
        }
        barometerHeights = barometer?.chartPoints.flatMap { segment in
            segment.map { TimelineChart.Point(time: $0.time, value: height(of: $0.value, in: .barometer)) }.cut(to: span(of: .barometer))
        } ?? []
    }

    // Room over the highest for the word "Forecast" and a high's own figure.
    /// The heights the plot spans.
    static let heights: ClosedRange<Double> = 0 ... 1.12

    /// The series with something to draw, in the order the key names them.
    var drawn: [OverlaidSeries] {
        weather.filter { !$0.isEmpty }.flatMap { series -> [OverlaidSeries] in
            series.quantity == .pressure && barometer != nil ? [.weather(.pressure), .barometer] : [.weather(series.quantity)]
        } + health.map { .health($0.quantity) }
    }

    /// The span of the plot's height `series` is fitted to.
    func span(of series: OverlaidSeries) -> ClosedRange<Double> {
        switch series {
        case .health(.sleep): 0 ... 0.22
        case .health(.heartRateVariability): 0.26 ... 0.35
        // Clear of the levels, which would read as parts of a line crossing them; down to the plot's
        // foot, but for a margin, once nothing stands there.
        case .weather, .barometer: health.isEmpty ? 0.06 ... 1 : 0.39 ... 1
        }
    }

    /// The lowest and the highest value written of `series`, or nil while it has none.
    func extremes(of series: OverlaidSeries) -> ClosedRange<Double>? {
        seriesExtremes[series]
    }

    /// How high `value` of `series` stands, from 0 to 1; halfway up its span for a series whose values
    /// are all one.
    func height(of value: Double, in series: OverlaidSeries) -> Double {
        let span = span(of: series)
        guard let extremes = scale(of: series), extremes.upperBound > extremes.lowerBound else {
            return (span.lowerBound + span.upperBound) / 2
        }
        let share = (value - extremes.lowerBound) / (extremes.upperBound - extremes.lowerBound)
        return span.lowerBound + share * (span.upperBound - span.lowerBound)
    }

    /// The values at the ends of the span of `series`.
    func scale(of series: OverlaidSeries) -> ClosedRange<Double>? {
        switch series {
        case .weather(.pressure), .barometer: pressureScale
        case .weather: extremes(of: series)
        case .health(let quantity): healthScales[quantity]
        }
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
        let barometer = barometerHeights.last?.last.map { [(OverlaidSeries.barometer, $0.value)] } ?? []
        let marks = health.compactMap { series -> (OverlaidSeries, Double)? in
            guard let last = series.marks.last else { return nil }
            return (.health(series.quantity), height(of: last.value, in: .health(series.quantity)))
        }
        return Dictionary(uniqueKeysWithValues: lines + barometer + marks)
    }

    /// Where the lines cross the moment at `time`: how high each stands there, between the two
    /// points either side of it; none of a line that has a gap there.
    func crossings(at time: Date) -> [OverlaidSeries: Double] {
        let crossings = weather.compactMap { series -> (OverlaidSeries, Double)? in
            guard let value = (series.segments + [series.forecast]).lazy.compactMap({ $0.value(at: time) }).first else { return nil }
            return (.weather(series.quantity), height(of: value, in: .weather(series.quantity)))
        }
        let barometer = barometerHeights.lazy.compactMap { $0.value(at: time) }.first.map { [(OverlaidSeries.barometer, $0)] } ?? []
        return Dictionary(uniqueKeysWithValues: crossings + barometer)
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
