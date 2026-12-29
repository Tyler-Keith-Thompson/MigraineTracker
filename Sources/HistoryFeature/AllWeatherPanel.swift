import AllWeatherChart
import DesignSystem
import PressureTimelineModule
import SwiftUI

/// Everything the history holds around each entry in one plot: the weather's sea-level pressure,
/// temperature and humidity and the US Air Quality Index as lines over each other, and, while the person
/// shares them in Health and the period holds some, their sleep and heart rate variability
/// (``OverlaidChart``).
///
/// The barometer's line joins them on the pressure's scale only where it moved differently from the
/// weather for hours (``BarometerSeries``).
///
/// Each line runs from its own low to its own high, so what moved together shows at a glance; the key
/// under the plot (``SeriesKey``) holds the real values in the person's units, the newest or those at the
/// moment selected, and tapping some brings their series forward together. A finger on the
/// plot, or VoiceOver's swipe up or down on it, selects the moment.
///
/// A callout over the plot, on the half away from the moment, says what started then, with × and "Add a
/// migraine here"; the key says the values and the header the time.
///
/// While it draws sleep or heart rate variability, a button (ⓘ) after the title shows how to read them
/// (``/AllWeatherChart/HealthLegend``) between the caption and the plot, until tapped again.
struct AllWeatherPanel: View {
    /// The charts whose weather the plot draws.
    let charts: PressureCharts
    /// The person's sleep and heart rate variability over the charts' period, or nil without either.
    let health: HistoryHealth?
    /// The entries of the period the plot marks.
    let marks: PainMarks
    /// When the earliest entry in the period started, of any kind, whatever the filter shows, which
    /// the whole history's span reaches back to.
    let firstEntry: Date?
    /// The moment selected on the screen's lines, or nil while none is.
    let selected: PressureMoment?
    /// The haptics the scrub has called for, which the feedback plays on each change of.
    let pulse: TimelineScrub.Pulse
    // The locale, calendar and time zone come from the formatter, as in PressureTimelinePanel.
    /// How the moment selected is written and said.
    let formatter: MomentFormatter
    /// The series the person brought forward, or empty while all are at full strength; one the
    /// period holds nothing of fades no other.
    @Binding var forward: Set<OverlaidSeries>
    /// Whether the legend of the sleep and the heart rate variability shows, while either is drawn.
    @Binding var showsHealthLegend: Bool
    /// Moves the selection by what the person did on the plot.
    let scrub: (TimelineScrub.Action) -> Void
    /// The time the lines' selection stands at, as the screen holds it whenever it is asked, which a
    /// finger on the chart moves.
    let selection: Binding<Date?>
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    /// The callout of the moment selected, or of the migraine just added there, over the plot, or
    /// nil while there is neither.
    let callout: ChartCallout?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var partSpacing
    // Kept while the moment moves, which nothing it holds depends on.
    @State private var remembered = Remembered<AllWeatherDrawing.Inputs, AllWeatherDrawing>()

    var body: some View {
        let drawing = remembered.output(of: inputs, AllWeatherDrawing.init)
        let (plot, span) = (drawing.plot, drawing.span)
        let words = AllWeatherWords(drawing: drawing, marks: marks, formatter: formatter, selected: selected)
        let legend = HealthLegendWords(plot, logHoldsOtherKinds: formatter.logHoldsOtherKinds)
        VStack(alignment: .leading, spacing: partSpacing) {
            VStack(alignment: .leading, spacing: lineSpacing) {
                AllWeatherHeader(
                    time: words.time,
                    legendButton: legend.map { HealthLegendButton(label: $0.buttonLabel, isOpen: $showsHealthLegend) }
                )
                .zIndex(1)
                InlineNote(plot.drawn.isEmpty ? "Nothing to chart for this period yet." : caption(drawing))
                    // The plot and the key say it, but for a chart with nothing in it.
                    .accessibilityHidden(!plot.drawn.isEmpty)
            }
            // Over the plot rather than under the key, which ends at the foot of an iPhone's screen: there
            // a tap on the button would seem to do nothing.
            if let legend, showsHealthLegend {
                HealthLegend(legend)
                    .transition(.opacity)
            }
            if !plot.drawn.isEmpty {
                VStack(alignment: .leading, spacing: lineSpacing) {
                    chart(words)
                        // Over the ends written under it, and with the outer one over the key, so a
                        // callout taller than the plot covers them.
                        .zIndex(1)
                    if dynamicTypeSize.isAccessibilitySize {
                        TimelineEnds(span: span)
                    }
                }
                .zIndex(1)
                SeriesKey(entries: words.entries, forward: $forward)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(trigger: pulse) { _, new in
            new.feedback.map(\.sensoryFeedback)
        }
    }

    /// What the plot's lines, averages and Health data are worked out from, which no moment is in.
    var inputs: AllWeatherDrawing.Inputs {
        AllWeatherDrawing.Inputs(
            charts: charts, health: health, firstEntry: firstEntry,
            locale: formatter.locale, calendar: formatter.calendar, timeZone: formatter.timeZone
        )
    }

    private func chart(_ words: AllWeatherWords) -> some View {
        OverlaidChart(words, over: charts.period, forward: forward, scrub: scrub, selection: selection, action: addAction)
            // Before the room for the symbols, so it lays out in the chart's frame. Clear of the rule, whose
            // dots say where each line stands, and from the plot's top, so it covers the word "Forecast" whole
            // rather than leaving a sliver of it.
            .calloutOverPlot(
                callout, domain: words.drawing.plot.domain, selected: selected?.interval.start, selection: selection, isOverlaid: true
            )
            .roomForPainSymbols(of: marks)
    }

    /// Adding a migraine at the moment selected, or nil while none can be added there.
    private var addAction: OverlaidChart.Action? {
        guard let selected, !selected.isForecast, let addMigraine else { return nil }
        return OverlaidChart.Action(name: addMigraine.words(at: selected)) { addMigraine.add(selected) }
    }

    // Short enough for one line on an iPhone at the default size, so the key under the plot stays on the
    // screen. The dashes are the forecast's by the word on the plot, which the accessibility sizes have
    // no room for there.
    /// How to read the plot, in words under the header: what a line's height says, what the dashes are
    /// where the plot doesn't, and what the upright lines are while there are any.
    private func caption(_ drawing: AllWeatherDrawing) -> String {
        let weather = drawing.weather
        let isLabelled = !dynamicTypeSize.isAccessibilitySize || weather.allSatisfy(\.forecast.isEmpty)
        let forecast = isLabelled ? nil : "Dashed: forecast."
        let pain = marks.marked.isEmpty ? nil : marks.distinguishesKinds ? "Upright: pain." : "Upright: migraines."
        let lines = switch (drawing.grain, drawing.plot.barometer == nil) {
        case (.asRead, true): "Each line spans its low to high."
        case (.day, true): "Daily averages, each low to high."
        case (.week, true): "Weekly averages, each low to high."
        case (.asRead, false): "Barometer on pressure's scale."
        case (.day, false): "Daily averages. Barometer on pressure's scale."
        case (.week, false): "Weekly averages. Barometer on pressure's scale."
        }
        return [lines, forecast, pain].compactMap(\.self).joined(separator: " ")
    }
}
