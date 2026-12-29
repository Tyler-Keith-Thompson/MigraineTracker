import Accessibility
import Foundation
import SwiftUI

/// The chart of all the weather as an Audio Graph: time across, and each series from its own low to its
/// own high, as the plot draws it, each point saying its real value.
struct OverlaidAudioGraph {
    /// The series, in the order the key names them.
    let series: [Series]
    /// What the chart is and the time it covers: "All weather over time, the past week".
    let title: String
    /// What the series hold, in words.
    let summary: String
    /// How a time is said.
    let timeStyle: Date.FormatStyle

    /// One series' points and how its values are said.
    struct Series {
        /// The series' name: "Relative humidity", or "Forecast relative humidity".
        let name: String
        /// Whether the points join into a line, or each stands alone, as a night does.
        let isContinuous: Bool
        /// The points, oldest first.
        let points: [Point]
    }

    /// One point: when, how high it stands on the plot from 0 to 1, and its value in words.
    struct Point {
        let time: Date
        let height: Double
        let spoken: String
    }
}

extension OverlaidAudioGraph: @MainActor AXChartDescriptorRepresentable {
    func makeChartDescriptor() -> AXChartDescriptor {
        let times = series.flatMap(\.points).map(\.time.timeIntervalSinceReferenceDate)
        let timeStyle = timeStyle
        return AXChartDescriptor(
            title: title,
            summary: summary,
            xAxis: AXNumericDataAxisDescriptor(
                title: "Time", range: (times.min() ?? 0) ... (times.max() ?? 0), gridlinePositions: []
            ) { time in
                Date(timeIntervalSinceReferenceDate: time).formatted(timeStyle)
            },
            yAxis: AXNumericDataAxisDescriptor(title: "From each one's low to its high", range: 0 ... 1, gridlinePositions: []) { height in
                height.formatted(.percent.precision(.fractionLength(0)))
            },
            additionalAxes: [],
            series: series.map { series in
                AXDataSeriesDescriptor(
                    name: series.name,
                    isContinuous: series.isContinuous,
                    dataPoints: series.points.map { point in
                        AXDataPoint(x: point.time.timeIntervalSinceReferenceDate, y: point.height, additionalValues: [], label: point.spoken)
                    }
                )
            }
        )
    }
}
