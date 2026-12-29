import Accessibility
import Foundation
import SwiftUI

// What the graph is made from rather than the graph: its every point says its value in words, up to 2,000
// of them, which only a person who plays it needs, and the chart is given it anew at each moment.
/// The chart of all the weather's Audio Graph (``OverlaidAudioGraph``), made only once it is asked for.
struct AllWeatherAudioGraph {
    /// What the plot draws and where.
    let plot: OverlaidPlot
    /// The period the plot covers.
    let period: HistoryPeriod
    /// How a time is said.
    let timeStyle: Date.FormatStyle
    /// How the Health data's values are said.
    let formatter: MomentFormatter

    /// What the chart is and the time it covers: "All weather over time, past week".
    var title: String {
        "All weather over time, \(period.span)"
    }

    /// The graph: each line with its forecast after it, then the barometer's and the Health data, those with a point alone.
    var graph: OverlaidAudioGraph {
        let lines = plot.weather.flatMap { series in
            [
                (series.spokenName, series.segments.flatMap(\.self)),
                ("Forecast \(series.quantity.title.lowercased())", series.forecast)
            ].map { name, points in
                OverlaidAudioGraph.Series(name: name, isContinuous: true, points: points.map { point in
                    OverlaidAudioGraph.Point(
                        time: point.time, height: plot.height(of: point.value, in: .weather(series.quantity)), spoken: series.spokenValue(point.value)
                    )
                })
            }
        }
        let marks = plot.health.map { series in
            OverlaidAudioGraph.Series(name: series.quantity.title, isContinuous: false, points: series.marks.map { mark in
                OverlaidAudioGraph.Point(
                    time: mark.days.start,
                    height: plot.height(of: mark.value, in: .health(series.quantity)),
                    spoken: [series.quantity.spoken(mark.value, locale: formatter.locale), formatter.comparison(of: mark, in: series.quantity)]
                        .compactMap(\.self).joined(separator: ", ")
                )
            })
        }
        // The real readings, at the heights of a line whose offset is out, off the scale's ends included.
        let barometer = plot.barometer.map { series in
            OverlaidAudioGraph.Series(name: formatter.spokenBarometer, isContinuous: true, points: series.segments.flatMap(\.self).map { point in
                OverlaidAudioGraph.Point(
                    time: point.time,
                    height: min(max(plot.height(of: point.value, in: .barometer), 0), 1),
                    spoken: series.spokenValue(point.reading)
                )
            })
        }
        let summaries = plot.weather.filter { !$0.isEmpty }.map { "\($0.spokenName): \($0.summary)" }
            + [plot.barometer.map { "\(formatter.spokenBarometer): \($0.summary)" }].compactMap(\.self)
            + plot.health.map { "\($0.quantity.title): \(formatter.summary(of: $0))" }
        return OverlaidAudioGraph(
            series: (lines + [barometer].compactMap(\.self) + marks).filter { !$0.points.isEmpty },
            title: title,
            summary: summaries.joined(separator: " "),
            timeStyle: timeStyle
        )
    }
}

extension AllWeatherAudioGraph: @MainActor AXChartDescriptorRepresentable {
    func makeChartDescriptor() -> AXChartDescriptor {
        graph.makeChartDescriptor()
    }
}
