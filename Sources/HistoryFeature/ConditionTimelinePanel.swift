import DesignSystem
import PressureTimelineModule
import SwiftUI

/// One weather condition over the history screen's period, the temperature or the humidity, as a
/// line, with a dashed upright line at the start of each migraine logged in the period while the
/// marks are shown, or, under the same title, a sentence saying the period holds no value of it.
///
/// It draws and reads as the pressure panels do (``PressureTimelinePanel``): the line breaks where
/// the history has a gap, a finger dragged along it selects the moment under it on every line of
/// the screen, and VoiceOver reads it as one element, steps the selection with a swipe up or down,
/// offers to add a migraine at the moment selected, and plays it as an Audio Graph.
struct ConditionTimelinePanel: View {
    /// The line to draw.
    let timeline: ConditionTimeline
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
            Text("\(timeline.condition.title), over time")
                .font(.title2Bold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if timeline.segments.isEmpty {
                Text(timeline.condition.nothingToChart)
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
        let condition = timeline.condition
        let locale = locale
        return TimelineChart(
            segments: timeline.segments.map { $0.points.map { TimelineChart.Point(time: $0.time, value: $0.value) } },
            valueTitle: condition.spokenName,
            axisLabel: { condition.digits($0, locale: locale) },
            spokenValue: { condition.spoken($0, locale: locale) },
            name: condition.spokenName,
            summary: summary,
            span: span,
            period: period,
            markedMigraines: markedMigraines,
            selected: selected,
            formatter: formatter,
            identifier: condition.timelineIdentifier,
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
        let unit = "\(timeline.condition.spokenName) in \(timeline.condition.symbol)"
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

    /// What VoiceOver says the chart shows: "From 40 to 68 degrees Fahrenheit. 3 migraines
    /// marked.", "All at 64 percent. No migraines in this period.", and so on.
    private var summary: String {
        guard let range = timeline.valueRange else {
            return ""
        }
        let condition = timeline.condition
        let lowest = condition.digits(range.lowerBound, locale: locale)
        let highest = condition.digits(range.upperBound, locale: locale)
        let values = lowest == highest
            ? "All at \(condition.spoken(range.lowerBound, locale: locale))."
            : "From \(lowest) to \(condition.spoken(range.upperBound, locale: locale))."
        return "\(values) \(TimelineChart.marks(migraines, shown: showsMigraines))"
    }
}
