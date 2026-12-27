import Charts
import DesignSystem
import SwiftUI

/// A history line's marks: its runs over a fill of the front blue fading to clear, a run of one point
/// as a dot, and the forecast's points after them, dashed. The one chart at a time
/// (``TimelineChart``) and each band of all the weather (``WeatherBandChart``) draw with it.
struct TimelineLine: ChartContent {
    /// The line's runs of points, oldest first, each joined by one stroke.
    let segments: [[TimelineChart.Point]]
    /// The forecast's points after the line, oldest first, joined by one dashed stroke; none for a
    /// line without a forecast.
    let forecast: [TimelineChart.Point]
    /// What the line measures, as the chart's marks name it: "Pressure".
    let valueTitle: String
    /// The plot's lowest value, where the fill starts.
    let floor: Double

    var body: some ChartContent {
        ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
            // Under the line, from the plot's floor up to it, fading to clear, as Home's sparkline
            // is filled; from the floor rather than from zero, which would pull every pressure
            // chart's scale down to zero.
            ForEach(segment, id: \.time) { point in
                AreaMark(
                    x: .value("Time", point.time),
                    yStart: .value(valueTitle, floor),
                    yEnd: .value(valueTitle, point.value),
                    series: .value("Stretch", index)
                )
                .foregroundStyle(Self.areaFill)
            }
            // A series per segment, so the line stops at each gap rather than crossing it.
            ForEach(segment, id: \.time) { point in
                LineMark(
                    x: .value("Time", point.time),
                    y: .value(valueTitle, point.value),
                    series: .value("Stretch", index)
                )
                .foregroundStyle(Color.front)
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
            // A line of one point draws nothing, so a lone point shows as a dot.
            if segment.count == 1, let point = segment.first {
                PointMark(x: .value("Time", point.time), y: .value(valueTitle, point.value))
                    .foregroundStyle(Color.front)
            }
        }
        // A series of its own after the line's, dashed in the line's color, so it reads as the same
        // pressure going on, and apart from what was recorded by more than the shade.
        ForEach(forecast, id: \.time) { point in
            LineMark(
                x: .value("Time", point.time),
                y: .value(valueTitle, point.value),
                series: .value("Stretch", segments.count)
            )
            .foregroundStyle(Color.front)
            .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
        }
    }

    /// The fill under the line: the front blue fading to clear from the top of the plot down.
    private static var areaFill: LinearGradient {
        LinearGradient(colors: [Color.front.opacity(0.28), Color.front.opacity(0)], startPoint: .top, endPoint: .bottom)
    }
}

extension [TimelineChart.Point] {
    // The line's own range with a tenth of it either side, so the line never touches the plot's top
    // or its floor, where the fill starts; a flat line gets a unit either side.
    /// The values a chart of these points spans: 0 to 1 when none is a number.
    var paddedRange: ClosedRange<Double> {
        let values = map(\.value).filter(\.isFinite)
        guard let low = values.min(), let high = values.max() else { return 0 ... 1 }
        let margin = high > low ? (high - low) / 10 : 1
        return (low - margin) ... (high + margin)
    }

    // Joined to the line's last point when the forecast's first hour follows it, so the dashes go on
    // from where the line stops rather than a gap after it.
    /// These points of a forecast as a chart draws them: from `last`, the line's last point, when the
    /// first comes `width` seconds after it, a bucket on.
    func going(onFrom last: TimelineChart.Point?, every width: TimeInterval) -> [TimelineChart.Point] {
        guard let first, let last, last.time.addingTimeInterval(width) == first.time else { return self }
        return [last] + self
    }
}
