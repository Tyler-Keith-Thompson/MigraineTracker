import Charts
import DesignSystem
import SwiftUI

/// A history line's marks: its runs over a fill of the front blue fading to clear, a run of one point
/// as a dot, and the forecast's points after them, dashed. The one chart at a time
/// (``TimelineChart``) draws with it, and all the weather's (``OverlaidChart``), once for each series in
/// a ``Look`` of its own.
package struct TimelineLine: ChartContent {
    /// The line's runs of points, oldest first, each joined by one stroke.
    package let segments: [[TimelinePoint]]
    /// The forecast's points after the line, oldest first, joined by one dashed stroke; none for a
    /// line without a forecast.
    package let forecast: [TimelinePoint]
    /// What the line measures, as the chart's marks name it: "Pressure".
    package let valueTitle: String
    /// The plot's lowest value, where the fill starts.
    package let floor: Double
    /// How the line is drawn.
    package var look = Look()

    /// The marks of a line, given each of these.
    package init(
        segments: [[TimelinePoint]], forecast: [TimelinePoint], valueTitle: String, floor: Double,
        look: TimelineLine.Look = Look()
    ) {
        self.segments = segments
        self.forecast = forecast
        self.valueTitle = valueTitle
        self.floor = floor
        self.look = look
    }

    package var body: some ChartContent {
        ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
            // Under the line, from the plot's floor up to it, fading to clear, as Home's sparkline
            // is filled; from the floor rather than from zero, which would pull every pressure
            // chart's scale down to zero.
            ForEach(look.isFilled ? segment : [], id: \.time) { point in
                AreaMark(
                    x: .value("Time", point.time),
                    yStart: .value(valueTitle, floor),
                    yEnd: .value(valueTitle, point.value),
                    series: .value("Stretch", "\(valueTitle) \(index)")
                )
                .foregroundStyle(areaFill)
            }
            // A series per segment, so the line stops at each gap rather than crossing it, named by what
            // the line measures, so no run joins another line's on a chart of several.
            ForEach(segment, id: \.time) { point in
                LineMark(
                    x: .value("Time", point.time),
                    y: .value(valueTitle, point.value),
                    series: .value("Stretch", "\(valueTitle) \(index)")
                )
                .foregroundStyle(look.color)
                .lineStyle(StrokeStyle(lineWidth: look.width))
            }
            // A line of one point draws nothing, so a lone point shows as a dot.
            if segment.count == 1, let point = segment.first {
                PointMark(x: .value("Time", point.time), y: .value(valueTitle, point.value))
                    .foregroundStyle(look.color)
            }
        }
        // A series of its own after the line's, dashed in the line's color, so it reads as the same
        // pressure going on, and apart from what was recorded by more than the shade.
        ForEach(forecast, id: \.time) { point in
            LineMark(
                x: .value("Time", point.time),
                y: .value(valueTitle, point.value),
                series: .value("Stretch", "\(valueTitle) \(segments.count)")
            )
            .foregroundStyle(look.color)
            .lineStyle(StrokeStyle(lineWidth: look.width, dash: [6, 4]))
        }
    }

    /// The fill under the line: its color fading to clear from the top of the plot down.
    private var areaFill: LinearGradient {
        LinearGradient(colors: [look.color.opacity(0.28), look.color.opacity(0)], startPoint: .top, endPoint: .bottom)
    }
}

extension TimelineLine {
    /// How a line is drawn: in the front blue, 2 points wide and filled, unless told otherwise.
    package struct Look {
        /// The color of the line and of the fill under it.
        package var color = Color.front
        /// How wide the line is, in points.
        package var width: CGFloat = 2
        /// Whether the space under the line is filled.
        package var isFilled = true
    }
}

extension [TimelinePoint] {
    // The line's own range with a tenth of it either side, so the line never touches the plot's top
    // or its floor, where the fill starts; a flat line gets a unit either side.
    /// The values a chart of these points spans: 0 to 1 when none is a number.
    package var paddedRange: ClosedRange<Double> {
        let values = map(\.value).filter(\.isFinite)
        guard let low = values.min(), let high = values.max() else { return 0 ... 1 }
        let margin = high > low ? (high - low) / 10 : 1
        return (low - margin) ... (high + margin)
    }

    // Joined to the line's last point when the forecast's first hour follows it, so the dashes go on
    // from where the line stops rather than a gap after it.
    /// These points of a forecast as a chart draws them: from `last`, the line's last point, when the
    /// first comes `width` seconds after it, a bucket on.
    package func going(onFrom last: TimelinePoint?, every width: TimeInterval) -> [TimelinePoint] {
        guard let first, let last, last.time.addingTimeInterval(width) == first.time else { return self }
        return [last] + self
    }
}
