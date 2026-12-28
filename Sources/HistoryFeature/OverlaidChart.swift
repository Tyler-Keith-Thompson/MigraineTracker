import DesignSystem
import PressureTimelineModule
import SwiftUI

/// The one plot of all the weather: the pressure, temperature, humidity and air quality as lines over
/// each other, each from its own low to its own high (``OverlaidPlot``), dashed where they are the
/// forecast, over the person's sleep as quiet bars along the foot and their heart rate variability as a
/// short level a day; with a dashed upright line at each entry marked and a solid one at the moment
/// selected.
///
/// Each series' symbol stands at the end of its line, past the plot's trailing edge. While the person
/// brings one series forward the others fade, and its own lowest and highest values are written on the
/// plot, the only figures on it.
///
/// A finger dragged along the plot selects the moment under it. VoiceOver reads the plot as one element,
/// steps the moment with a swipe up or down, adds a migraine there with a custom action, and plays the
/// series as an Audio Graph.
struct OverlaidChart: View {
    /// What the plot draws and where.
    let plot: OverlaidPlot
    /// The marks of ``plot``'s lines and Health data.
    let content: OverlaidChartContent
    /// The times the plot spans, and how the axis writes them.
    let span: TimelineSpan
    /// The entries marked.
    let marks: PainMarks
    /// The series brought forward, or nil while all are at full strength.
    let forward: OverlaidSeries?
    /// The lowest and the highest values of the series brought forward, as the plot writes them; nil with none.
    let extremes: OverlaidChartOverlay.Extremes?
    /// What VoiceOver says the plot shows: the moment selected, or what the series hold.
    let spoken: String
    /// The plot as an Audio Graph, whose title VoiceOver names the plot by.
    let audioGraph: AllWeatherAudioGraph
    /// The moment selected, or nil while none is.
    let selected: PressureMoment?
    /// Moves the selection by what the person did on the plot.
    let scrub: (TimelineScrub.Action) -> Void
    /// The time the lines' selection stands at, as the screen holds it whenever it is asked, which a
    /// finger on the chart moves.
    let selection: Binding<Date?>
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    /// The callout of the moment selected, or of the migraine just added there, drawn over the top of
    /// the plot, or nil while there is neither.
    let callout: ChartCallout?
    @ScaledMetric(relativeTo: .largeTitle) private var symbolColumn: CGFloat = 24
    @ScaledSpacing(.withinItem) private var symbolSpacing

    var body: some View {
        OverlaidChartMarks(content: content, span: span, marks: marks, forward: forward, selection: selection)
            .equatable()
            // Over the chart rather than among its marks, so a moment leaves the chart as it is: Swift
            // Charts draws all of it again for any change in it, and a change of content around the pain
            // marks can take them with it.
            .overlayPreferenceValue(ChartPlotKey.self) { frame in
                if let frame {
                    OverlaidChartOverlay(
                        plot: plot, frame: frame, column: symbolColumn, forward: forward, extremes: extremes,
                        moment: selected?.interval, marked: marks.marked.map(\.start)
                    )
                    .allowsHitTesting(false)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.trailing, symbolColumn)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(audioGraph.title)
            .accessibilityValue(spoken)
            .accessibilityAdjustableAction(adjust)
            .accessibilityActions {
                if let selected, !selected.isForecast, let addMigraine {
                    Button(addMigraine.words(at: selected)) {
                        addMigraine.add(selected)
                    }
                }
            }
            .accessibilityChartDescriptor(audioGraph)
            .accessibilityIdentifier("allWeatherChart")
            // Before the room for the symbols, so it lays out in the chart's frame. Clear of the rule, whose
            // dots say where each line stands, and from the plot's top, so it covers the word "Forecast" whole
            // rather than leaving a sliver of it.
            .calloutOverPlot(callout, domain: plot.domain, selected: selected?.interval.start, selection: selection, isOverlaid: true)
            // The symbols stand over the plot, so room for them above it, or they'd cover the caption.
            .padding(.top, marks.distinguishesKinds ? PainMarkStyle.symbolSize + symbolSpacing : 0)
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        TimelineChart.adjust(direction, scrub: scrub)
    }
}
