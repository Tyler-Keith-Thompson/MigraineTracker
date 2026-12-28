import Foundation

/// What a plot's lines, bars and levels are and how high each stands.
struct OverlaidChartContent: Equatable {
    /// The weather's lines, in the order the key names them.
    let lines: [Line]
    /// The Health data, in the order the key names it.
    let health: [Health]

    /// One line of the weather's, each point's value its height on the plot.
    struct Line: Equatable {
        let quantity: WeatherSeries.Quantity
        let segments: [[TimelineChart.Point]]
        let forecast: [TimelineChart.Point]
    }

    /// One kind of Health data's bars or levels, each one's value its height on the plot.
    struct Health: Equatable {
        let quantity: HealthSeries.Quantity
        let bars: [HealthSeries.Bar]
    }
}

extension OverlaidChartContent {
    /// What `plot` draws.
    init(_ plot: OverlaidPlot) {
        lines = plot.weather.map { series in
            Line(
                quantity: series.quantity,
                segments: series.segments.map { plot.fitted($0, of: series.quantity) },
                forecast: plot.fitted(series.forecast, of: series.quantity)
            )
        }
        health = plot.health.map { series in
            Health(quantity: series.quantity, bars: series.bars(within: plot.domain).map { bar in
                HealthSeries.Bar(start: bar.start, end: bar.end, value: plot.height(of: bar.value, in: .health(series.quantity)))
            })
        }
    }
}
