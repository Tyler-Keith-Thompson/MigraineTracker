import Charts
import DesignSystem
import SwiftUI

/// The Swift Charts chart of all the weather, with the lines, the Health data, the forecast's shade, the
/// entries' marks and the axis, and nothing of the moment selected.
///
/// Swift Charts draws a whole chart again for any change in it, and four lines of up to 500 points take
/// longer than a frame. Equal to another that draws the same, so SwiftUI leaves the chart alone while a
/// finger moves the moment, which ``OverlaidChart`` draws over it.
struct OverlaidChartMarks: View, Equatable {
    /// The lines and the Health data, at their heights on the plot.
    let content: OverlaidChartContent
    /// The times the plot spans, and how the axis writes them.
    let span: TimelineSpan
    /// The entries marked.
    let marks: PainMarks
    /// The series brought forward, or empty while all are at full strength.
    let forward: Set<OverlaidSeries>
    /// Whether the chart takes the height it is offered rather than ``plotHeight``.
    let fillsHeight: Bool
    // Left out of ==, as a binding can't be compared; it reads and moves the screen's state, so the one
    // the chart was first given stays right.
    /// The time the selection stands at, which a finger on the chart moves.
    let selection: Binding<Date?>
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    // Tall enough for four lines to part, and low enough that the key under it stays on an iPhone's
    // screen. Scaled with the largest style, which grows least, for the same reason.
    @ScaledMetric(relativeTo: .largeTitle) private var compactHeight: CGFloat = 200
    // An iPad's plot is twice as wide or more, where lines this low would read as flat.
    @ScaledMetric(relativeTo: .largeTitle) private var regularHeight: CGFloat = 340
    @ScaledSpacing(.withinItem) private var symbolSpacing

    // What the chart draws; its environment and scaled metrics redraw it on their own.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.content == rhs.content && lhs.span == rhs.span && lhs.marks == rhs.marks && lhs.forward == rhs.forward
            && lhs.fillsHeight == rhs.fillsHeight
    }

    var body: some View {
        Chart {
            // First, so the shade lies under everything drawn after it.
            if let start = content.lines.compactMap(\.forecast.first?.time).min() {
                forecastSpan(from: start)
            }
            ForEach(content.health, id: \.quantity) { series in
                healthMarks(series)
            }
            ForEach(linesBackToFront, id: \.series) { line in
                TimelineLine(
                    segments: line.segments,
                    forecast: line.forecast,
                    valueTitle: line.series.title,
                    floor: OverlaidPlot.heights.lowerBound,
                    look: look(of: line.series)
                )
            }
            // Over the lines, which the person reads around them.
            ForEach(marks.uniqueMarked, id: \.id) { entry in
                painMark(PainMarkStyle(entry.kind.category), at: entry.start)
            }
        }
        .chartXScale(domain: span.domain)
        .chartXSelection(value: selection)
        .chartYScale(domain: OverlaidPlot.heights)
        // No figures: the series share the plot's height, not a scale.
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                    .foregroundStyle(Color.hairline)
                if !dynamicTypeSize.isAccessibilitySize, let time = value.as(Date.self) {
                    AxisValueLabel {
                        Text(time.formatted(span.timeStyle))
                            .font(.footnoteRegular)
                            .foregroundStyle(Color.inkMuted)
                    }
                }
            }
        }
        .reportsChartPlot()
        .chartPlotStyle { $0.frame(height: plotHeight) }
    }

    /// How tall the plot is, or nil to take the height it is offered.
    private var plotHeight: CGFloat? {
        fillsHeight ? nil : horizontalSizeClass == .regular ? regularHeight : compactHeight
    }

    // The pressure over the others at rest, as it is what the person follows first.
    /// The lines in the order they are drawn: the faded ones, those brought forward, and last the one that
    /// leads.
    var linesBackToFront: [OverlaidChartContent.Line] {
        let others = content.lines.filter { $0.series != leading }
        return others.filter { !forward.contains($0.series) } + others.filter { forward.contains($0.series) }
            + content.lines.filter { $0.series == leading }
    }

    /// The series of the line filled and drawn last: the pressure at rest or while it is brought forward,
    /// else the first line brought forward in the key's order; nil while only Health data is.
    private var leading: OverlaidSeries? {
        let pressure = OverlaidSeries.weather(.pressure)
        return forward.leavesAtFullStrength(pressure) ? pressure : content.lines.map(\.series).first(where: forward.contains)
    }

    // One fill alone: four over each other would read as mud.
    /// How a line is drawn: thicker while it leads or is brought forward, filled while it leads, and faded
    /// while only others are brought forward.
    func look(of series: OverlaidSeries) -> TimelineLine.Look {
        TimelineLine.Look(
            color: series.color.opacity(strength(of: series)),
            width: series == leading || forward.contains(series) ? 3 : 1.5,
            isFilled: series == leading
        )
    }

    /// How strong `series` is drawn: full, or faint while only others are brought forward.
    private func strength(of series: OverlaidSeries) -> Double {
        forward.leavesAtFullStrength(series) ? 1 : 0.2
    }

    // A mark well below the usual by its strength and its distance from the line, not by a color of its
    // own, as the signal's red would call one short night an alarm.
    /// Sleep as bars from the plot's foot, or the heart rate variability as levels, each at full strength
    /// where it is well below the usual and fainter elsewhere, under a thin line at what is usual.
    @ChartContentBuilder private func healthMarks(_ series: OverlaidChartContent.Health) -> some ChartContent {
        let overlaid = OverlaidSeries.health(series.quantity)
        let color = overlaid.color.opacity(strength(of: overlaid))
        ForEach(series.bars, id: \.start) { bar in
            let mark = color.opacity(
                series.quantity.markOpacity(
                    isWellBelowUsual: bar.isWellBelowUsual, hasUsual: !series.usual.isEmpty, isForward: forward.contains(overlaid)
                )
            )
            switch series.quantity {
            case .sleep:
                RectangleMark(
                    xStart: .value("From", bar.start), xEnd: .value("To", bar.end),
                    yStart: .value(overlaid.title, 0), yEnd: .value(overlaid.title, bar.value)
                )
                .foregroundStyle(mark)
            case .heartRateVariability:
                RuleMark(xStart: .value("From", bar.start), xEnd: .value("To", bar.end), y: .value(overlaid.title, bar.value))
                    .foregroundStyle(mark)
                    .lineStyle(
                        StrokeStyle(lineWidth: HealthSeries.Quantity.levelWidth(isWellBelowUsual: bar.isWellBelowUsual), lineCap: .round)
                    )
            }
        }
        ForEach(Array(series.usual.enumerated()), id: \.offset) { index, run in
            ForEach(run, id: \.time) { point in
                LineMark(
                    x: .value("Time", point.time), y: .value(overlaid.title, point.value),
                    series: .value("Stretch", "Usual \(overlaid.title) \(index)")
                )
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: HealthSeries.Quantity.usualLineWidth))
            }
        }
    }

    /// An entry's dashed line, with its kind's symbol over it once the marks tell kinds apart.
    @ChartContentBuilder private func painMark(_ style: PainMarkStyle, at start: Date) -> some ChartContent {
        let rule = RuleMark(x: .value("Pain", start))
            .foregroundStyle(style.color)
            .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
        if marks.distinguishesKinds {
            // Overflow left alone, as on the other charts, or a symbol near an edge moves the axis's labels.
            rule.annotation(position: .top, spacing: symbolSpacing, overflowResolution: .init(x: .disabled, y: .disabled)) {
                style.symbol
                    .fill(style.color)
                    .frame(width: PainMarkStyle.symbolSize, height: PainMarkStyle.symbolSize)
            }
        } else {
            rule
        }
    }

    // Labelled but at the accessibility sizes, where the word would be wider than the span; the caption
    // over the plot says it there.
    /// The span from `start` to the plot's end, shaded as the forecast's.
    @ChartContentBuilder private func forecastSpan(from start: Date) -> some ChartContent {
        let shade = RectangleMark(xStart: .value("Time", start), xEnd: .value("Time", span.domain.upperBound))
            .foregroundStyle(Color.chartForecastSpan)
        if dynamicTypeSize.isAccessibilitySize {
            shade
        } else {
            shade.annotation(position: .overlay, alignment: .topTrailing) {
                Text("Forecast")
                    .font(.footnoteRegular)
                    .foregroundStyle(Color.inkMuted)
                    .padding(.horizontal, .withinItem)
            }
        }
    }
}
