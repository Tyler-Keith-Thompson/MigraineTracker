import AllWeatherChart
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
    let segments: [[TimelinePoint]]
    /// The forecast's points after the line, oldest first, joined by one dashed stroke; none for a
    /// line without a forecast.
    var forecast: [TimelinePoint] = []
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
    // One chart at a time, so it leaves room on a phone's screen for the header above it: at 200 a
    // week's daily swing and each migraine's mark still read apart on a phone's width. Scaled, rather
    // than fixed, so it grows with the axis labels' text.
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 200
    @ScaledSpacing(.withinItem) private var symbolSpacing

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
        // Before the room for the symbols, so it lays out in the chart's frame.
        .calloutOverPlot(callout, domain: span.domain, selected: selected?.interval.start, selection: selection)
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
        direction.step(scrub)
    }
}
