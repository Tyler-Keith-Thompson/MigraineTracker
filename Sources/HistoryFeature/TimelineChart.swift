import CalloutPlacementModule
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
    /// How the vertical axis writes a value and the Audio Graph says one.
    let valueStyle: TimelineValueStyle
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
    /// The time the lines' selection stands at, as the screen holds it whenever it is asked, which a
    /// finger on the chart moves.
    let selection: Binding<Date?>
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    /// The callout of the moment selected, or of the migraine just added there, drawn over the top of
    /// the plot, or nil while there is neither.
    let callout: ChartCallout?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // One chart at a time, so it leaves room on a phone's screen for the header above it: at 200 a
    // week's daily swing and each migraine's mark still read apart on a phone's width. Scaled, rather
    // than fixed, so it grows with the axis labels' text.
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 200
    @ScaledSpacing(.withinItem) private var symbolSpacing
    // Between the callout and the rule beside it, and the plot's top over it.
    @ScaledSpacing(.betweenItems) private var calloutGap
    // Wide enough for a moment's hours with its day, and the two actions, on a line each at the
    // default size. A plot under 480 points (every iPhone held upright), whose 0.6 is narrower, gets
    // the compact callout, which leaves out what the header shows.
    @ScaledMetric(relativeTo: .footnote) private var calloutWidth: CGFloat = 288

    var body: some View {
        TimelineChartMarks(content: TimelineChartMarks.Content(
            segments: segments, forecast: forecast, valueTitle: valueTitle, valueStyle: valueStyle, span: span, marks: marks
        ), selection: selection)
        .equatable()
        // Over the chart rather than among its marks, so a moment leaves the chart as it is: Swift Charts
        // draws all of it again for any change in it, and a change of content around the pain marks took
        // every one of them with it on the person's iPhone (MT-124).
        .overlayPreferenceValue(ChartPlotKey.self) { frame in
            if let frame, let selectedRuleTime {
                MomentRule(plot: ChartPlot(frame: frame, domain: span.domain, selected: selectedRuleTime))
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
                Button(addMigraine.words(at: selected)) {
                    addMigraine.add(selected)
                }
            }
        }
        .accessibilityChartDescriptor(TimelineAudioGraph(
            segments: segments, forecast: forecast, valueTitle: valueTitle, spokenValue: valueStyle.spoken,
            name: name, summary: summary, timeStyle: span.timeStyle, period: period
        ))
        .accessibilityIdentifier(identifier)
        // After the chart's own accessibility, which ignores its children, so the callout's buttons
        // are elements of their own; before the room for the symbols, so it lays out in the chart's
        // frame.
        .overlayPreferenceValue(ChartPlotKey.self, alignment: .topLeading) { frame in
            if let callout {
                let plot = frame.map { ChartPlot(frame: $0, domain: span.domain, selected: selected?.interval.start) }
                CalloutLayout(plot: plot, gap: calloutGap, maxWidth: calloutWidth, spansChart: dynamicTypeSize.isAccessibilitySize) {
                    callout.compact(plot.map { CalloutPlacement.isCompact(plotWidth: $0.frame.width, maxWidth: calloutWidth) } == true)
                }
            }
        }
        // The symbols stand over the plot, so room for them above it, or they'd cover the caption.
        .padding(.top, marks.distinguishesKinds ? PainMarkStyle.symbolSize + symbolSpacing : 0)
    }

    /// Where the moment's rule stands: the selected moment's start, or nil while none is selected
    /// or it starts past the chart's end.
    private var selectedRuleTime: Date? {
        selected.map(\.interval.start).flatMap { $0 <= span.domain.upperBound ? $0 : nil }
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
}

extension TimelineChart {
    /// One point of a line: when its bucket starts, and its value there.
    struct Point: Equatable {
        let time: Date
        let value: Double
    }
}

/// The times a history line chart spans, and how it writes them, in the screen's locale, calendar
/// and time zone.
struct TimelineSpan: Equatable {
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
        let first = firstPoint ?? (period == .all ? firstEntry : nil) ?? interval.start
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
