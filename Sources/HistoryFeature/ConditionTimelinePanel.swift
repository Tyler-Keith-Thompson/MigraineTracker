import DesignSystem
import PressureTimelineModule
import SwiftUI

/// One weather condition over the history screen's period, the temperature, the humidity or the
/// air quality index, under a header that shows its newest value or the value at the moment
/// selected, as a line over a soft fill, with a dashed upright line at the start of each entry logged in the period that the filter
/// shows, in its kind's color, while the marks are shown, or, under the same title, a sentence
/// saying the period holds no value of it.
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
    /// The entries of the period the chart marks; while they aren't known none is marked and
    /// VoiceOver says they can't be shown.
    let marks: PainMarks
    /// When the earliest entry in the period started, of any kind, whatever the filter shows, which
    /// the whole history's span reaches back to.
    let firstEntry: Date?
    /// The moment selected on the screen's lines, or nil while none is.
    let selected: PressureMoment?
    // On the chart, which is there while a finger drags, rather than on the callout, which shows
    // only once it lifts.
    /// The haptics the scrub has called for, which the feedback plays on each change of: a light tick
    /// for a move into another moment, a stronger tap for one holding a migraine or a break in a
    /// line. It changes only under a finger, so nothing plays when VoiceOver steps or the selection
    /// is cleared.
    let pulse: TimelineScrub.Pulse
    // The locale, calendar and time zone come from the formatter, as in PressureTimelinePanel.
    /// How VoiceOver says the moment selected, and the locale, calendar and time zone the chart's
    /// words are written in.
    let formatter: MomentFormatter
    /// Moves the selection by what the person did on the chart.
    let scrub: (TimelineScrub.Action) -> Void
    /// Asks when a migraine added at a moment started, or nil while none can be added.
    let addMigraine: ((PressureMoment) -> Void)?
    /// The callout of the moment selected, over the chart, or nil while none is.
    let callout: MomentCallout?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing

    private var locale: Locale { formatter.locale }
    private var calendar: Calendar { formatter.calendar }
    private var timeZone: TimeZone { formatter.timeZone }

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            ChartHeader(title: timeline.condition.title, reading: headerReading)
            if timeline.segments.isEmpty {
                Text(timeline.condition.nothingToChart)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                InlineNote(caption)
                    .accessibilityHidden(true)
                chart
                    // Over the ends written under it, so a callout taller than the chart covers them.
                    .zIndex(1)
                if dynamicTypeSize.isAccessibilitySize {
                    TimelineEnds(span: span)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(trigger: pulse) { _, new in
            new.feedback.map(\.sensoryFeedback)
        }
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
            marks: marks,
            selected: selected,
            formatter: formatter,
            identifier: condition.timelineIdentifier,
            scrub: scrub,
            addMigraine: addMigraine,
            callout: callout
        )
    }

    /// What the header shows: the value at the moment selected, or the line's newest with when it
    /// was; nil while the line has no point.
    private var headerReading: ChartHeader.Reading? {
        if let selected {
            let reading = selected.conditions.first { $0.condition == timeline.condition }
            return ChartHeader.Reading(value: reading.map(formatter.value(of:)) ?? "No reading", time: formatter.time(of: selected))
        }
        guard let latest = timeline.segments.last?.points.last else { return nil }
        let interval = DateInterval(start: latest.time, duration: timeline.bucketWidth)
        return ChartHeader.Reading(
            value: timeline.condition.written(latest.value, locale: locale),
            time: "Latest: \(formatter.time(of: interval))"
        )
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        TimelineChart.adjust(direction, scrub: scrub)
    }

    /// What the chart draws, in words under its title: the unit, and the marks while there are any.
    private var caption: String {
        let unit = timeline.condition.unitCaption
        return marks.caption.map { "\(unit). \($0)" } ?? unit
    }

    /// The times the chart spans, and how it writes them.
    private var span: TimelineSpan {
        TimelineSpan(
            firstPoint: timeline.segments.first?.points.first?.time,
            period: period,
            interval: interval,
            firstEntry: firstEntry,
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
        return "\(values) \(marks.spoken(in: locale))"
    }
}
