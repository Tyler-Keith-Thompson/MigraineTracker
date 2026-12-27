import Accessibility
import Foundation
import SwiftUI

/// A history line as an Audio Graph: time across, the value up, the line's points as one series and
/// the forecast's as another while there is one.
struct TimelineAudioGraph {
    /// The line's runs of points, oldest first.
    let segments: [[TimelineChart.Point]]
    /// The forecast's points after the line, oldest first; none for a line without a forecast.
    let forecast: [TimelineChart.Point]
    /// What the line measures, as the vertical axis names it: "Pressure".
    let valueTitle: String
    /// How a value is said.
    let spokenValue: (Double) -> String
    /// The line's name as VoiceOver says it: "Weather sea-level pressure".
    let name: String
    /// What the chart holds, in words.
    let summary: String
    /// How a time is said.
    let timeStyle: Date.FormatStyle
    /// The period the line covers.
    let period: HistoryPeriod
    /// Whether the points join into a line, or each stands alone, as a night does.
    var isContinuous = true
}

extension TimelineAudioGraph: @MainActor AXChartDescriptorRepresentable {
    func makeChartDescriptor() -> AXChartDescriptor {
        let points = segments.flatMap(\.self)
        let times = (points + forecast).map(\.time.timeIntervalSinceReferenceDate)
        let values = (points + forecast).map(\.value)
        let timeStyle = timeStyle
        let xAxis = AXNumericDataAxisDescriptor(
            title: "Time",
            range: (times.min() ?? 0) ... (times.max() ?? 0),
            gridlinePositions: []
        ) { time in
            Date(timeIntervalSinceReferenceDate: time).formatted(timeStyle)
        }
        let yAxis = AXNumericDataAxisDescriptor(
            title: valueTitle,
            range: (values.min() ?? 0) ... (values.max() ?? 0),
            gridlinePositions: [],
            valueDescriptionProvider: spokenValue
        )
        let series = AXDataSeriesDescriptor(
            name: name,
            isContinuous: isContinuous,
            dataPoints: points.map { AXDataPoint(x: $0.time.timeIntervalSinceReferenceDate, y: $0.value) }
        )
        let forecastSeries = AXDataSeriesDescriptor(
            name: "Forecast",
            isContinuous: true,
            dataPoints: forecast.map { AXDataPoint(x: $0.time.timeIntervalSinceReferenceDate, y: $0.value) }
        )
        return AXChartDescriptor(
            title: "\(name) over time, \(period.span)",
            summary: summary,
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: forecast.isEmpty ? [series] : [series, forecastSeries]
        )
    }
}
