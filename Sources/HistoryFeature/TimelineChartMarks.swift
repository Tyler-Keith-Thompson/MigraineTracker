import AllWeatherChart
import Charts
import DesignSystem
import SwiftUI

/// The Swift Charts chart of one history line: its runs, its forecast in a shaded span, the entries'
/// marks and the axes, and nothing of the moment selected.
///
/// Swift Charts draws a whole chart again for any change in it, which takes longer than a frame for a line
/// of 500 points. Equal to another that draws the same, so SwiftUI leaves the chart alone while a finger
/// moves the moment, which ``TimelineChart`` draws over it.
struct TimelineChartMarks: View, Equatable {
    /// What the chart draws.
    let content: Content
    // Left out of ==, as a binding can't be compared; it reads and moves the screen's state, so the one
    // the chart was first given stays right.
    /// The time the selection stands at, which a finger on the chart moves.
    let selection: Binding<Date?>
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var symbolSpacing

    // What the chart draws; its environment and scaled metrics redraw it on their own.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.content == rhs.content
    }

    var body: some View {
        Chart {
            // First, so the shade lies under the lines and marks drawn after it.
            if let start = content.forecast.first?.time {
                forecastSpan(from: start)
            }
            TimelineLine(segments: content.segments, forecast: content.forecast, valueTitle: content.valueTitle, floor: yDomain.lowerBound)
            // Keyed by each entry's identifier rather than its place in the list: the segments'
            // ForEach (TimelineLine) is keyed by offset too, and keys two ForEach share give Swift Charts no
            // way to tell their marks apart as the content changes around them (the moment's rule
            // going, MT-124). An entry the log holds twice is one mark, as it is one start.
            ForEach(content.marks.uniqueMarked, id: \.id) { entry in
                let style = PainMarkStyle(entry.kind.category)
                // The symbol only once the kinds need telling apart, so a log of migraines alone
                // keeps its plain dashed lines.
                if content.marks.distinguishesKinds {
                    RuleMark(x: .value("Pain", entry.start))
                        .foregroundStyle(style.color)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        // Overflow left alone: a symbol by the trailing axis, resolved, moved the axis's labels
                        // from one drawing to the next.
                        .annotation(position: .top, spacing: symbolSpacing, overflowResolution: .init(x: .disabled, y: .disabled)) {
                            style.symbol
                                .fill(style.color)
                                .frame(width: PainMarkStyle.symbolSize, height: PainMarkStyle.symbolSize)
                        }
                } else {
                    RuleMark(x: .value("Pain", entry.start))
                        .foregroundStyle(style.color)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                }
            }
        }
        .chartXScale(domain: content.span.domain)
        .chartXSelection(value: selection)
        .chartYScale(domain: yDomain)
        // Aligned, so the first and last labels sit inside the chart rather than cut off at its
        // edges. At the accessibility sizes even two dates don't fit under the line, so the
        // chart's ends are written under it instead (`TimelineEnds`).
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                    .foregroundStyle(Color.hairline)
                AxisTick()
                    .foregroundStyle(Color.hairline)
                if !dynamicTypeSize.isAccessibilitySize, let time = value.as(Date.self) {
                    AxisValueLabel {
                        Text(time.formatted(content.span.timeStyle))
                            .font(.footnoteRegular)
                            .foregroundStyle(Color.inkMuted)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: dynamicTypeSize.isAccessibilitySize ? 2 : 4)) { value in
                AxisGridLine()
                    .foregroundStyle(Color.hairline)
                AxisTick()
                    .foregroundStyle(Color.hairline)
                if let number = value.as(Double.self) {
                    AxisValueLabel {
                        Text(content.valueStyle.digits(number))
                            .font(.footnoteRegular.monospacedDigit())
                            .foregroundStyle(Color.inkMuted)
                    }
                }
            }
        }
        .reportsChartPlot()
    }

    /// The values the chart's vertical axis spans.
    private var yDomain: ClosedRange<Double> {
        (content.segments.flatMap(\.self) + content.forecast).paddedRange
    }

    // Labelled in the shade's top corner but at the accessibility sizes, where the word would be wider
    // than the span; the caption over the chart says it there.
    /// The span from `start` to the chart's end, shaded as the forecast's.
    @ChartContentBuilder private func forecastSpan(from start: Date) -> some ChartContent {
        let shade = RectangleMark(xStart: .value("Time", start), xEnd: .value("Time", content.span.domain.upperBound))
            .foregroundStyle(Color.chartForecastSpan)
        if dynamicTypeSize.isAccessibilitySize {
            shade
        } else {
            shade.annotation(position: .overlay, alignment: .topLeading, spacing: symbolSpacing) {
                Text("Forecast")
                    .font(.footnoteRegular)
                    .foregroundStyle(Color.inkMuted)
                    .padding(.withinItem)
            }
        }
    }
}

extension TimelineChartMarks {
    /// What a history line's chart draws.
    struct Content: Equatable {
        /// The line's runs of points, oldest first, each joined by one stroke.
        let segments: [[TimelinePoint]]
        /// The forecast's points after the line, oldest first; none for a line without a forecast.
        let forecast: [TimelinePoint]
        /// What the line measures, as the chart's marks name it: "Pressure".
        let valueTitle: String
        /// How the vertical axis writes a value.
        let valueStyle: TimelineValueStyle
        /// The times the chart spans, and how it writes them.
        let span: TimelineSpan
        /// The entries the chart marks.
        let marks: PainMarks
    }
}
