import BarometerService
import Charts
import DesignSystem
import PressureTimelineModule
import PressureUnits
import SwiftUI

/// One source's pressure over the history screen's period, as a line, with a dashed upright line at
/// the start of each migraine logged in the period while the marks are shown, or, under the same
/// title, a sentence saying the period holds no reading of the source.
///
/// The line breaks where the history has a gap, and a point with no neighbor shows as a dot.
/// VoiceOver reads the chart as one element: its name and period, then the range of pressures and
/// how many migraines are marked, that they're hidden, or that they can't be shown when the log
/// isn't read.
struct PressureTimelinePanel: View {
    /// The line to draw.
    let timeline: PressureTimeline
    /// The period the line covers, which VoiceOver names.
    let period: HistoryPeriod
    /// The span of time the period covered when it was read, which the chart spans.
    let interval: DateInterval
    /// When each migraine in the period started, or nil while they aren't known; then none is
    /// marked and VoiceOver says they can't be shown.
    let migraines: [Date]?
    /// Whether the migraines are marked.
    let showsMigraines: Bool
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8
    // The screen's main charts, so taller than the histograms' 220 points: at 300 a week's daily
    // swing and each migraine's mark read apart on a phone's width, still under a screen's height at
    // the largest text. Scaled, rather than fixed, so it grows with the axis labels' text.
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 300

    /// The starts of the migraines the chart marks: all of them while the marks are shown, none
    /// while they're hidden or not known.
    var markedMigraines: [Date] {
        showsMigraines ? migraines ?? [] : []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text("\(timeline.source.chartTitle), over time")
                .font(.title2Bold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if timeline.segments.isEmpty {
                Text(timeline.source.nothingToChart)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textPrimary)
            } else {
                Text(caption)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
                chart
                if dynamicTypeSize.isAccessibilitySize {
                    ends
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chart: some View {
        Chart {
            ForEach(Array(timeline.segments.enumerated()), id: \.offset) { index, segment in
                // A series per segment, so the line stops at each gap rather than crossing it.
                ForEach(segment.points, id: \.time) { point in
                    LineMark(
                        x: .value("Time", point.time),
                        y: .value("Pressure", point.pressure.value),
                        series: .value("Stretch", index)
                    )
                    .foregroundStyle(Color.chartLine)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }
                // A line of one point draws nothing, so a lone point shows as a dot.
                if segment.points.count == 1, let point = segment.points.first {
                    PointMark(x: .value("Time", point.time), y: .value("Pressure", point.pressure.value))
                        .foregroundStyle(Color.chartLine)
                }
            }
            ForEach(Array(markedMigraines.enumerated()), id: \.offset) { _, start in
                RuleMark(x: .value("Migraine", start))
                    .foregroundStyle(Color.chartMarker)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: .automatic(includesZero: false))
        // Aligned, so the first and last labels sit inside the chart rather than cut off at its
        // edges. At the accessibility sizes even two dates don't fit under the line, so the chart's
        // ends are written under it instead (`ends`).
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisTick()
                if !dynamicTypeSize.isAccessibilitySize, let time = value.as(Date.self) {
                    AxisValueLabel {
                        Text(time.formatted(timeStyle))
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
                if let pressure = value.as(Double.self) {
                    AxisValueLabel {
                        Text(Measurement(value: pressure, unit: timeline.unit.dimension).formatted(style).digits)
                            .font(.bodyRegular)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
        }
        .frame(height: chartHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(timeline.source.spokenName) over time, \(period.span)")
        .accessibilityValue(summary)
        .accessibilityIdentifier(timeline.source.timelineIdentifier)
    }

    /// What the chart draws, in words under its title: the unit, and the marks while there are any.
    private var caption: String {
        let unit = "Pressure in \(timeline.unit.dimension.symbol)"
        return markedMigraines.isEmpty ? unit : "\(unit). Dashed lines: migraines"
    }

    /// The dates at the chart's two ends, under its left and right edges, for the accessibility
    /// sizes, where the chart has no room to label its times.
    private var ends: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(domain.lowerBound.formatted(timeStyle))
            Spacer(minLength: lineSpacing)
            Text(domain.upperBound.formatted(timeStyle))
        }
        .font(.bodyRegular)
        .foregroundStyle(Color.textSecondary)
        .accessibilityHidden(true)
    }

    // The period's own start, so the charts of every source and period line up with the time they
    // name; for the whole history, which has no start of its own, the earliest point or migraine. A
    // point stands at its bucket's start, which can come before the period's.
    /// The times the chart spans, up to the end of the period.
    private var domain: ClosedRange<Date> {
        let firstPoint = timeline.segments.first?.points.first?.time ?? interval.start
        let others = period == .all ? migraines ?? [] : [interval.start]
        let start = (others + [firstPoint]).min() ?? firstPoint
        return min(start, interval.end) ... interval.end
    }

    // Hours across a day or two, days across a few months, and months beyond.
    /// How the chart writes a time, by how long it spans, in the screen's locale, calendar and time
    /// zone.
    private var timeStyle: Date.FormatStyle {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
        if span <= 2 * 86_400 {
            return style.hour()
        } else if span <= 120 * 86_400 {
            return style.month(.abbreviated).day()
        } else {
            return style.month(.abbreviated).year()
        }
    }

    /// How the axis and VoiceOver write a pressure: the timeline's unit, the screen's locale.
    private var style: PressureFormatStyle {
        .pressure(in: timeline.unit).locale(locale)
    }

    /// What VoiceOver says the chart shows: "From 29.80 to 30.12 inches of mercury. 3 migraines
    /// marked.", "All at 29.92 inches of mercury. No migraines in this period.", "... Migraines
    /// hidden.", or "... Migraines can't be shown right now."
    private var summary: String {
        guard let range = timeline.pressureRange else {
            return ""
        }
        let lowest = range.lowerBound.formatted(style)
        let highest = range.upperBound.formatted(style)
        let pressures = lowest == highest
            ? "All at \(lowest.spoken)."
            : "From \(lowest.digits) to \(highest.spoken)."
        return "\(pressures) \(marks)"
    }

    /// The migraines' part of what VoiceOver says.
    private var marks: String {
        // Unknown before hidden: the button that hides them isn't there while they're unknown.
        guard let migraines else {
            return "Migraines can't be shown right now."
        }
        return switch (showsMigraines, migraines.count) {
        case (false, _): "Migraines hidden."
        case (true, 0): "No migraines in this period."
        case (true, 1): "1 migraine marked."
        case (true, let count): "\(count) migraines marked."
        }
    }
}

extension PressureSource {
    // The histogram panel's titles, written again here rather than shared, since each panel's words
    // are its own to change. Only this panel says when a source has nothing to chart.
    /// The chart's title: "Weather, sea level" or "Your phone's barometer".
    fileprivate var chartTitle: String {
        switch self {
        case .weather: "Weather, sea level"
        case .barometer: "Your phone's barometer"
        }
    }

    /// The chart's name as VoiceOver says it: "Weather sea-level pressure" or "Phone barometer
    /// pressure".
    fileprivate var spokenName: String {
        switch self {
        case .weather: "Weather sea-level pressure"
        case .barometer: "Phone barometer pressure"
        }
    }

    /// What the panel says in place of a chart when the period holds no reading of the source.
    fileprivate var nothingToChart: String {
        switch self {
        case .weather: "No weather data for this period yet."
        case .barometer: "No barometer readings in this period. The app reads the barometer while it's open."
        }
    }

    /// The chart's accessibility identifier, which tests find it by.
    fileprivate var timelineIdentifier: String {
        switch self {
        case .weather: "weatherTimeline"
        case .barometer: "barometerTimeline"
        }
    }
}
