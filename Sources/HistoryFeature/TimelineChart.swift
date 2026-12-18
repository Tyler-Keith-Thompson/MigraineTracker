import Charts
import DesignSystem
import PressureTimelineModule
import SwiftUI

/// One line over the history screen's period, as the pressure and the weather conditions' panels
/// draw it: the line's runs, a dashed upright line at the start of each migraine marked, and a solid
/// one at the moment selected on the screen's lines.
///
/// The line breaks between runs, and a run of one point shows as a dot. A finger dragged along the
/// chart selects the moment under it; lifting the finger keeps it selected. VoiceOver reads the
/// chart as one element, named by ``name`` and the period, valued by ``value``; swiping up or down
/// steps the selection a moment on or back, a custom action adds a migraine at the moment selected,
/// and the chart plays as an Audio Graph.
struct TimelineChart: View {
    /// The line's runs of points, oldest first, each joined by one stroke.
    let segments: [[Point]]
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
    /// The starts of the migraines the chart marks.
    let markedMigraines: [Date]
    /// The moment selected on the screen's lines, or nil while none is.
    let selected: PressureMoment?
    /// How VoiceOver says the moment selected.
    let formatter: MomentFormatter
    /// The chart's accessibility identifier, which tests find it by.
    let identifier: String
    /// Moves the selection by what the person did on the chart.
    let scrub: (TimelineScrub.Action) -> Void
    /// Asks when a migraine added at a moment started, or nil while none can be added.
    let addMigraine: ((PressureMoment) -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // The screen's main charts, so taller than the histograms' 220 points: at 300 a week's daily
    // swing and each migraine's mark read apart on a phone's width, still under a screen's height at
    // the largest text. Scaled, rather than fixed, so it grows with the axis labels' text.
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 300

    var body: some View {
        Chart {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                // A series per segment, so the line stops at each gap rather than crossing it.
                ForEach(segment, id: \.time) { point in
                    LineMark(
                        x: .value("Time", point.time),
                        y: .value(valueTitle, point.value),
                        series: .value("Stretch", index)
                    )
                    .foregroundStyle(Color.chartLine)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }
                // A line of one point draws nothing, so a lone point shows as a dot.
                if segment.count == 1, let point = segment.first {
                    PointMark(x: .value("Time", point.time), y: .value(valueTitle, point.value))
                        .foregroundStyle(Color.chartLine)
                }
            }
            ForEach(Array(markedMigraines.enumerated()), id: \.offset) { _, start in
                RuleMark(x: .value("Migraine", start))
                    .foregroundStyle(Color.chartMarker)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            // At the moment's start, where its point stands. Solid, wider and in the text's shade,
            // so it reads apart from the blue line and the dashed red migraines.
            if let selected {
                RuleMark(x: .value("Selected", selected.interval.start))
                    .foregroundStyle(Color.textPrimary)
                    .lineStyle(StrokeStyle(lineWidth: 3))
            }
        }
        .chartXScale(domain: span.domain)
        .chartXSelection(value: selection)
        .chartYScale(domain: .automatic(includesZero: false))
        // Aligned, so the first and last labels sit inside the chart rather than cut off at its
        // edges. At the accessibility sizes even two dates don't fit under the line, so the
        // chart's ends are written under it instead (`TimelineEnds`).
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisTick()
                if !dynamicTypeSize.isAccessibilitySize, let time = value.as(Date.self) {
                    AxisValueLabel {
                        Text(time.formatted(span.timeStyle))
                            .font(.bodyRegular)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: dynamicTypeSize.isAccessibilitySize ? 2 : 4)) { value in
                AxisGridLine()
                AxisTick()
                if let number = value.as(Double.self) {
                    AxisValueLabel {
                        Text(axisLabel(number))
                            .font(.bodyRegular)
                            .foregroundStyle(Color.textSecondary)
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
        // first finding the readout's button; offered only while a moment is selected.
        .accessibilityActions {
            if let selected, let addMigraine {
                Button("Add a migraine here") {
                    addMigraine(selected)
                }
            }
        }
        .accessibilityChartDescriptor(self)
        .accessibilityIdentifier(identifier)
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

    /// The migraines' part of what VoiceOver says a line holds: how many are marked, that they're
    /// hidden, or that they can't be shown while `migraines` aren't known.
    static func marks(_ migraines: [Date]?, shown: Bool) -> String {
        // Unknown before hidden: the button that hides them isn't there while they're unknown.
        guard let migraines else {
            return "Migraines can't be shown right now."
        }
        return switch (shown, migraines.count) {
        case (false, _): "Migraines hidden."
        case (true, 0): "No migraines in this period."
        case (true, 1): "1 migraine marked."
        case (true, let count): "\(count) migraines marked."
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
        let times = points.map(\.time.timeIntervalSinceReferenceDate)
        let values = points.map(\.value)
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
            dataPoints: zip(times, values).map { AXDataPoint(x: $0, y: $1) }
        )
        return AXChartDescriptor(
            title: "\(name) over time, \(period.span)",
            summary: summary,
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: [series]
        )
    }
}

/// The times a history line chart spans, and how it writes them, in the screen's locale, calendar
/// and time zone.
struct TimelineSpan {
    // The period's own start, so the charts of every line and period line up with the time they
    // name; for the whole history, which has no start of its own, the earliest point or migraine. A
    // point stands at its bucket's start, which can come before the period's.
    /// The times the chart spans, up to the end of the period.
    let domain: ClosedRange<Date>
    /// How the chart writes a time, by how long it spans.
    let timeStyle: Date.FormatStyle

    /// The span of a line whose first point stands at `firstPoint`, over `period` as read over
    /// `interval`, marking `migraines`.
    init(
        firstPoint: Date?, period: HistoryPeriod, interval: DateInterval, migraines: [Date]?, locale: Locale, calendar: Calendar,
        timeZone: TimeZone
    ) {
        let first = firstPoint ?? interval.start
        let others = period == .all ? migraines ?? [] : [interval.start]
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
    @ScaledMetric(relativeTo: .body) private var spacing: CGFloat = 8

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(span.domain.lowerBound.formatted(span.timeStyle))
            Spacer(minLength: spacing)
            Text(span.domain.upperBound.formatted(span.timeStyle))
        }
        .font(.bodyRegular)
        .foregroundStyle(Color.textSecondary)
        .accessibilityHidden(true)
    }
}
