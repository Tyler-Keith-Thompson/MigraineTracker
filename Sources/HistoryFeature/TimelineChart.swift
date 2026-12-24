import CalloutPlacementModule
import Charts
import Foundation
import MigraineLog
import DesignSystem
import PressureTimelineModule
import SwiftUI

/// One line over the history screen's period, as the pressure and the weather conditions' panels
/// draw it: the line's runs over a fill of the front blue fading to clear, the forecast's dashed after them in a shaded span labelled "Forecast"
/// when there is one, a dashed upright line at the start of each entry marked, in its kind's
/// color with its kind's symbol over it once the marks hold a kind other than a migraine, and a
/// solid one at the moment selected on the screen's lines.
///
/// The line breaks between runs, and a run of one point shows as a dot. A finger dragged along the
/// chart selects the moment under it; lifting the finger keeps it selected. VoiceOver reads the
/// chart as one element, named by ``name`` and the period, valued by ``value``; swiping up or down
/// steps the selection a moment on or back, a custom action adds a migraine at the moment selected,
/// and the chart plays as an Audio Graph.
struct TimelineChart: View {
    /// The line's runs of points, oldest first, each joined by one stroke.
    let segments: [[Point]]
    /// The forecast's points after the line, oldest first, joined by one dashed stroke; none for a
    /// line without a forecast.
    var forecast: [Point] = []
    /// What the line measures, as the Audio Graph's vertical axis names it: "Pressure".
    let valueTitle: String
    /// How the vertical axis writes a value.
    let axisLabel: (Double) -> String
    /// How the Audio Graph says a value.
    let spokenValue: (Double) -> String
    /// The line's name as VoiceOver says it: "Weather sea-level pressure".
    let name: String
    /// What VoiceOver says the chart holds while no moment is selected.
    let summary: String
    /// The times the chart spans, and how it writes them.
    let span: TimelineSpan
    /// The period the line covers, which VoiceOver names.
    let period: HistoryPeriod
    /// The entries the chart marks.
    let marks: PainMarks
    /// The moment selected on the screen's lines, or nil while none is.
    let selected: PressureMoment?
    /// How VoiceOver says the moment selected.
    let formatter: MomentFormatter
    /// The chart's accessibility identifier, which tests find it by.
    let identifier: String
    /// Moves the selection by what the person did on the chart.
    let scrub: (TimelineScrub.Action) -> Void
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: ((PressureMoment) -> Void)?
    /// The callout of the moment selected, or of the migraine just added there, drawn over the top of
    /// the plot, or nil while there is neither.
    let callout: ChartCallout?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // One chart at a time, so it leaves room on a phone's screen for the header above it: at 200 a
    // week's daily swing and each migraine's mark still read apart on a phone's width. Scaled, rather
    // than fixed, so it grows with the axis labels' text.
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 200
    // Fixed rather than scaled: a mark's symbol stands for its kind, which the key names in text
    // that grows, and a symbol grown with the text would hide the line under it.
    private let symbolSize: CGFloat = 10
    @ScaledSpacing(.withinItem) private var symbolSpacing
    // Between the callout and the rule beside it, and the plot's top over it.
    @ScaledSpacing(.betweenItems) private var calloutGap
    // Wide enough for a moment's hours with its day, and the two actions, on a line each at the
    // default size. A plot under 480 points (every iPhone held upright), whose 0.6 is narrower, gets
    // the compact callout, which leaves out what the header shows.
    @ScaledMetric(relativeTo: .footnote) private var calloutWidth: CGFloat = 288

    var body: some View {
        Chart {
            // First, so the shade lies under the lines and marks drawn after it.
            if let start = forecast.first?.time {
                forecastSpan(from: start)
            }
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                // Under the line, from the plot's floor up to it, fading to clear, as Home's sparkline
                // is filled; from the floor rather than from zero, which would pull every pressure
                // chart's scale down to zero.
                ForEach(segment, id: \.time) { point in
                    AreaMark(
                        x: .value("Time", point.time),
                        yStart: .value(valueTitle, yDomain.lowerBound),
                        yEnd: .value(valueTitle, point.value),
                        series: .value("Stretch", index)
                    )
                    .foregroundStyle(areaFill)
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
            // Keyed by each entry's identifier rather than its place in the list: the segments'
            // ForEach above is keyed by offset too, and keys two ForEach share give Swift Charts no
            // way to tell their marks apart as the content changes around them (the moment's rule
            // going, MT-124). An entry appended twice is one mark, as it is one start.
            ForEach(uniqueMarked, id: \.id) { entry in
                let style = PainMarkStyle(entry.kind.category)
                // The symbol only once the kinds need telling apart, so a log of migraines alone
                // keeps its plain dashed lines.
                if marks.distinguishesKinds {
                    RuleMark(x: .value("Pain", entry.start))
                        .foregroundStyle(style.color)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        // Overflow left alone: a symbol by the trailing axis, resolved, moved the axis's labels
                        // from one drawing to the next.
                        .annotation(position: .top, spacing: symbolSpacing, overflowResolution: .init(x: .disabled, y: .disabled)) {
                            style.symbol
                                .fill(style.color)
                                .frame(width: symbolSize, height: symbolSize)
                        }
                } else {
                    RuleMark(x: .value("Pain", entry.start))
                        .foregroundStyle(style.color)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
                }
            }
            // At the moment's start, where its point stands. Solid, wider and in the text's shade,
            // so it reads apart from the blue line and the dashed red migraines. Not past the chart's
            // end: VoiceOver can step into the forecast's moments on a chart that ends at now, whose
            // axis holds no time for them. Always in the chart, clear at its start while no moment
            // is, so clearing the moment changes a mark's color rather than the chart's content,
            // a change that took every pain mark with it on the person's iPhone (MT-124).
            RuleMark(x: .value("Selected", selectedRuleTime ?? span.domain.lowerBound))
                .foregroundStyle(selectedRuleTime == nil ? Color.clear : Color.ink)
                .lineStyle(StrokeStyle(lineWidth: 3))
        }
        .chartXScale(domain: span.domain)
        .chartXSelection(value: selection)
        .chartYScale(domain: yDomain)
        // Where the plot and the selection's rule stand, for the callout over the chart.
        .chartBackground { proxy in
            GeometryReader { geometry in
                Color.clear.preference(key: ChartPlotKey.self, value: ChartPlot(proxy: proxy, geometry: geometry, selected: selected?.interval.start))
            }
        }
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
                        Text(time.formatted(span.timeStyle))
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
                        Text(axisLabel(number))
                            .font(.footnoteRegular.monospacedDigit())
                            .foregroundStyle(Color.inkMuted)
                    }
                }
            }
        }
        .frame(height: chartHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) over time, \(period.span)")
        .accessibilityValue(selected.map(formatter.spoken) ?? summary)
        .accessibilityAdjustableAction(adjust)
        // On the chart, where VoiceOver steps to a moment, so a person adds a migraine there without
        // first finding the callout's button; offered only while a moment is selected.
        .accessibilityActions {
            if let selected, !selected.isForecast, let addMigraine {
                Button("Add a migraine here") {
                    addMigraine(selected)
                }
            }
        }
        .accessibilityChartDescriptor(self)
        .accessibilityIdentifier(identifier)
        // After the chart's own accessibility, which ignores its children, so the callout's buttons
        // are elements of their own; before the room for the symbols, so it lays out in the chart's
        // frame.
        .overlayPreferenceValue(ChartPlotKey.self, alignment: .topLeading) { plot in
            if let callout {
                CalloutLayout(plot: plot, gap: calloutGap, maxWidth: calloutWidth, spansChart: dynamicTypeSize.isAccessibilitySize) {
                    callout.compact(plot.map { CalloutPlacement.isCompact(plotWidth: $0.frame.width, maxWidth: calloutWidth) } == true)
                }
            }
        }
        // The symbols stand over the plot, so room for them above it, or they'd cover the caption.
        .padding(.top, marks.distinguishesKinds ? symbolSize + symbolSpacing : 0)
    }

    /// Where the moment's rule stands: the selected moment's start, or nil while none is selected
    /// or it starts past the chart's end.
    private var selectedRuleTime: Date? {
        selected.map(\.interval.start).flatMap { $0 <= span.domain.upperBound ? $0 : nil }
    }

    /// The entries marked, the first of each identifier alone.
    private var uniqueMarked: [MigraineEntry] {
        var seen = Set<UUID>()
        return marks.marked.filter { seen.insert($0.id).inserted }
    }

    // The line's own range with a tenth of it either side, so the line never touches the plot's top
    // or its floor, where the fill starts; a flat line gets a unit either side.
    /// The values the chart's vertical axis spans.
    private var yDomain: ClosedRange<Double> {
        let values = (segments.flatMap(\.self) + forecast).map(\.value).filter(\.isFinite)
        guard let low = values.min(), let high = values.max() else { return 0 ... 1 }
        let margin = high > low ? (high - low) / 10 : 1
        return (low - margin) ... (high + margin)
    }

    /// The fill under the line: the front blue fading to clear from the top of the plot down.
    private var areaFill: LinearGradient {
        LinearGradient(colors: [Color.front.opacity(0.28), Color.front.opacity(0)], startPoint: .top, endPoint: .bottom)
    }

    // Labelled in the shade's top corner but at the accessibility sizes, where the word would be wider
    // than the span; the caption over the chart says it there.
    /// The span from `start` to the chart's end, shaded as the forecast's.
    @ChartContentBuilder private func forecastSpan(from start: Date) -> some ChartContent {
        let shade = RectangleMark(xStart: .value("Time", start), xEnd: .value("Time", span.domain.upperBound))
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

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        Self.adjust(direction, scrub: scrub)
    }

    /// Steps the selection through `scrub` a moment on for VoiceOver's swipe up, or back for its
    /// swipe down.
    static func adjust(_ direction: AccessibilityAdjustmentDirection, scrub: (TimelineScrub.Action) -> Void) {
        switch direction {
        case .increment: scrub(.step(1))
        case .decrement: scrub(.step(-1))
        @unknown default: break
        }
    }

    // The chart reports the time under the finger while it's down and nil once it lifts, which
    // keeps the moment rather than dropping it; the moment's start is what it reads back.
    /// The time the chart's selection stands at, which a drag moves.
    private var selection: Binding<Date?> {
        Binding {
            selected?.interval.start
        } set: { date in
            scrub(date.map(TimelineScrub.Action.drag) ?? .lift)
        }
    }
}

extension TimelineChart {
    /// One point of a line: when its bucket starts, and its value there.
    struct Point {
        let time: Date
        let value: Double
    }
}

extension TimelineChart: @MainActor AXChartDescriptorRepresentable {
    /// The chart as an Audio Graph: time across, the value up, and the line's points as one series.
    func makeChartDescriptor() -> AXChartDescriptor {
        let points = segments.flatMap(\.self)
        let times = (points + forecast).map(\.time.timeIntervalSinceReferenceDate)
        let values = (points + forecast).map(\.value)
        let timeStyle = span.timeStyle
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
            isContinuous: true,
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

/// The times a history line chart spans, and how it writes them, in the screen's locale, calendar
/// and time zone.
struct TimelineSpan {
    // The period's own start, so the charts of every line and period line up with the time they
    // name; for the whole history, which has no start of its own, the earliest point or entry, of
    // any kind whatever the filter shows, so picking a kind doesn't move the axis. A point stands at
    // its bucket's start, which can come before the period's.
    /// The times the chart spans, up to the end of the period.
    let domain: ClosedRange<Date>
    /// How the chart writes a time, by how long it spans.
    let timeStyle: Date.FormatStyle

    /// The span of a line whose first point stands at `firstPoint`, over `period` as read over
    /// `interval`, in which the earliest entry logged started at `firstEntry`.
    init(
        firstPoint: Date?, period: HistoryPeriod, interval: DateInterval, firstEntry: Date?, locale: Locale, calendar: Calendar,
        timeZone: TimeZone
    ) {
        let first = firstPoint ?? interval.start
        let others = period == .all ? [firstEntry].compactMap(\.self) : [interval.start]
        let start = (others + [first]).min() ?? first
        domain = min(start, interval.end) ... interval.end
        // Hours across a day or two, days across a few months, and months beyond.
        let length = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
        if length <= 2 * 86_400 {
            timeStyle = style.hour()
        } else if length <= 120 * 86_400 {
            timeStyle = style.month(.abbreviated).day()
        } else {
            timeStyle = style.month(.abbreviated).year()
        }
    }
}

/// The dates at a line chart's two ends, under its left and right edges, for the accessibility
/// sizes, where the chart has no room to label its times.
struct TimelineEnds: View {
    let span: TimelineSpan
    @ScaledSpacing(.withinItem) private var spacing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(span.domain.lowerBound.formatted(span.timeStyle))
            Spacer(minLength: spacing)
            Text(span.domain.upperBound.formatted(span.timeStyle))
        }
        .font(.footnoteRegular)
        .foregroundStyle(Color.inkMuted)
        .accessibilityHidden(true)
    }
}
