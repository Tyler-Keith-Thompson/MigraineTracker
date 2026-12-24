import DesignSystem
import PressureTimelineModule
import SwiftUI

/// One weather condition over the history screen's period, the temperature, the humidity or the
/// air quality index, under a header that shows its newest value or the value at the moment
/// selected, as a line over a soft fill, going on dashed over the forecast's hours in a shaded span
/// labelled "Forecast" when it has a forecast, with a dashed upright line at the start of each entry logged in the period that the filter
/// shows, in its kind's color, while the marks are shown, or, under the same title, a sentence
/// saying the period holds no value of it when it has no forecast either. A period with no value of
/// it but a forecast draws the forecast alone.
///
/// It draws and reads as the pressure panels do (``PressureTimelinePanel``): the line breaks where
/// the history has a gap, a finger dragged along it selects the moment under it on every line of
/// the screen, and VoiceOver reads it as one element, steps the selection with a swipe up or down,
/// offers to add a migraine at the moment selected, and plays it as an Audio Graph.
struct ConditionTimelinePanel: View {
    /// The line to draw.
    let timeline: ConditionTimeline
    /// The forecast's line where this one stops, drawn dashed, or `nil` for a line with none.
    let forecast: ConditionTimeline?
    /// The period the line covers, which VoiceOver names.
    let period: HistoryPeriod
    /// The span of time the chart spans: the period's when it was read, and the forecast's past it
    /// while one shows.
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
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: ((PressureMoment) -> Void)?
    /// The callout of the moment selected, or of the migraine just added there, over the chart, or nil
    /// while there is neither.
    let callout: ChartCallout?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing

    private var locale: Locale { formatter.locale }
    private var calendar: Calendar { formatter.calendar }
    private var timeZone: TimeZone { formatter.timeZone }

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            ChartHeader(title: timeline.condition.title, reading: headerReading)
            // The forecast alone when the period holds no value, as the air quality's does where the
            // fill got no air for it; the words only with nothing at all to draw.
            if timeline.segments.isEmpty && forecastPoints.isEmpty {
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
            forecast: forecastPoints,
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
            let reading = selected.shownReading(of: timeline.condition)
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

    // Joined to the line's last point when the forecast's first hour follows it, as the pressure's
    // is, so the dashes go on from where the line stops rather than a gap after it.
    /// The forecast's points as the chart draws them, from this line's last point when the forecast
    /// follows on from it; none without a forecast.
    private var forecastPoints: [TimelineChart.Point] {
        let points = (forecast?.segments ?? []).flatMap(\.points)
        guard let first = points.first else { return [] }
        let last = timeline.segments.last?.points.last
        let joined = last.flatMap { $0.time.addingTimeInterval(timeline.bucketWidth) == first.time ? [$0] : nil } ?? []
        return (joined + points).map { TimelineChart.Point(time: $0.time, value: $0.value) }
    }

    /// What the chart draws, in words under its title: the unit, the forecast while it shows, and
    /// the marks while there are any.
    private var caption: String {
        let unit = timeline.condition.unitCaption
        let forecast = forecastPoints.isEmpty ? unit : "\(unit). Dashed: the forecast"
        return marks.caption.map { "\(forecast). \($0)" } ?? forecast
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
    /// marked.", "All at 64 percent. No migraines in this period.", with the forecast's range after
    /// the line's while one shows ("… Then the forecast, from 38 to 52 degrees Fahrenheit. …"), or
    /// the forecast's alone when the period holds no value ("Only the forecast, from 45 to 48, good.
    /// …"), and so on.
    private var summary: String {
        guard let range = timeline.valueRange else {
            return forecastSpoken.map { "Only the forecast, \($0). \(marks.spoken(in: locale))" } ?? ""
        }
        let condition = timeline.condition
        let lowest = condition.digits(range.lowerBound, locale: locale)
        let highest = condition.digits(range.upperBound, locale: locale)
        let values = lowest == highest
            ? "All at \(condition.spoken(range.lowerBound, locale: locale))."
            : "From \(lowest) to \(condition.spoken(range.upperBound, locale: locale))."
        let forecast = forecastSpoken.map { " Then the forecast, \($0)." } ?? ""
        return "\(values)\(forecast) \(marks.spoken(in: locale))"
    }

    /// The forecast's range in words, "from 38 to 52 degrees Fahrenheit", or "at 64 percent" when it
    /// holds one value; nil without a forecast.
    private var forecastSpoken: String? {
        guard !forecastPoints.isEmpty, let range = forecast?.valueRange else { return nil }
        let condition = timeline.condition
        let lowest = condition.digits(range.lowerBound, locale: locale)
        let highest = condition.digits(range.upperBound, locale: locale)
        return lowest == highest
            ? "at \(condition.spoken(range.lowerBound, locale: locale))"
            : "from \(lowest) to \(condition.spoken(range.upperBound, locale: locale))"
    }
}
