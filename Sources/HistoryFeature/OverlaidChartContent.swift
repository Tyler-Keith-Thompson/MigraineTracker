import Foundation

/// What a plot's lines, bars and levels are and how high each stands.
struct OverlaidChartContent: Equatable {
    /// The weather's lines and the barometer's, in the order the key names them.
    let lines: [Line]
    /// The Health data, in the order the key names it.
    let health: [Health]

    /// One line, each point's value its height on the plot.
    struct Line: Equatable {
        let series: OverlaidSeries
        let segments: [[TimelineChart.Point]]
        let forecast: [TimelineChart.Point]
    }

    /// One kind of Health data's bars or levels, each one's value its height on the plot.
    struct Health: Equatable {
        let quantity: HealthSeries.Quantity
        let bars: [HealthSeries.Bar]
        /// The line of what is usual, its runs oldest first; none with too few days for one.
        let usual: [[TimelineChart.Point]]
    }
}

extension OverlaidChartContent {
    /// What `plot` draws.
    init(_ plot: OverlaidPlot) {
        let weather = plot.weather.map { series in
            Line(
                series: .weather(series.quantity),
                segments: series.segments.map { plot.fitted($0, of: series.quantity) },
                forecast: plot.fitted(series.forecast, of: series.quantity)
            )
        }
        let barometer = plot.barometer == nil ? [] : [Line(series: .barometer, segments: plot.barometerHeights, forecast: [])]
        // After the pressure's, the first, which the key names it after too.
        lines = weather.prefix(1) + barometer + weather.dropFirst()
        health = plot.health.map { series in
            func height(_ value: Double) -> Double { plot.height(of: value, in: .health(series.quantity)) }
            return Health(
                quantity: series.quantity,
                bars: series.bars(within: plot.domain).map { bar in
                    HealthSeries.Bar(start: bar.start, end: bar.end, value: height(bar.value), isWellBelowUsual: bar.isWellBelowUsual)
                },
                usual: series.usualLine(within: plot.domain).map { run in
                    run.map { TimelineChart.Point(time: $0.time, value: height($0.value)) }
                }
            )
        }
    }
}
