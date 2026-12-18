import BarometerService
import DesignSystem
import PressureTimelineModule
import PressureUnits
import SwiftUI

/// One source's pressure over the history screen's period, as a line, with a dashed upright line at
/// the start of each migraine logged in the period while the marks are shown, or, under the same
/// title, a sentence saying the period holds no reading of the source.
///
/// The line breaks where the history has a gap, and a point with no neighbor shows as a dot. A
/// finger dragged along the chart selects the moment under it, which a solid upright line marks on
/// this chart and the screen's other line alike; lifting the finger keeps it selected.
///
/// VoiceOver reads the chart as one element: its name and period, then the range of pressures and
/// how many migraines are marked, that they're hidden, or that they can't be shown when the log
/// isn't read; or, once a moment is selected, the moment. Swiping up or down steps the selection
/// a moment on or back, a custom action adds a migraine at the moment selected, and the chart plays
/// as an Audio Graph.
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
    /// The moment selected on the screen's lines, or nil while none is.
    let selected: PressureMoment?
    /// How VoiceOver says the moment selected.
    let formatter: MomentFormatter
    /// Moves the selection by what the person did on the chart.
    let scrub: (TimelineScrub.Action) -> Void
    /// Asks when a migraine added at a moment started, or nil while none can be added.
    let addMigraine: ((PressureMoment) -> Void)?
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8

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
                    TimelineEnds(span: span)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chart: TimelineChart {
        let unit = timeline.unit.dimension
        let style = style
        return TimelineChart(
            segments: timeline.segments.map { $0.points.map { TimelineChart.Point(time: $0.time, value: $0.pressure.value) } },
            valueTitle: "Pressure",
            axisLabel: { Measurement(value: $0, unit: unit).formatted(style).digits },
            spokenValue: { Measurement(value: $0, unit: unit).formatted(style).spoken },
            name: timeline.source.spokenName,
            summary: summary,
            span: span,
            period: period,
            markedMigraines: markedMigraines,
            selected: selected,
            formatter: formatter,
            identifier: timeline.source.timelineIdentifier,
            scrub: scrub,
            addMigraine: addMigraine
        )
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        TimelineChart.adjust(direction, scrub: scrub)
    }

    /// What the chart draws, in words under its title: the unit, and the marks while there are any.
    private var caption: String {
        let unit = "Pressure in \(timeline.unit.dimension.symbol)"
        return markedMigraines.isEmpty ? unit : "\(unit). Dashed lines: migraines"
    }

    /// The times the chart spans, and how it writes them.
    private var span: TimelineSpan {
        TimelineSpan(
            firstPoint: timeline.segments.first?.points.first?.time,
            period: period,
            interval: interval,
            migraines: migraines,
            locale: locale,
            calendar: calendar,
            timeZone: timeZone
        )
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
        return "\(pressures) \(TimelineChart.marks(migraines, shown: showsMigraines))"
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
