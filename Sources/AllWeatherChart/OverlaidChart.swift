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
/// brings some series forward the others fade; with one alone forward its own lowest and highest values are
/// written on the plot, the only figures on it, where the plot is tall enough to hold them.
///
/// A finger dragged along the plot selects the moment under it. VoiceOver reads the plot as one element,
/// steps the moment with a swipe up or down, offers ``action`` there, and plays the series as an Audio Graph.
package struct OverlaidChart: View {
    /// What the plot draws and where.
    let plot: OverlaidPlot
    /// The marks of ``plot``'s lines and Health data.
    let content: OverlaidChartContent
    /// The times the plot spans, and how the axis writes them.
    package let span: TimelineSpan
    /// The entries marked.
    package let marks: PainMarks
    /// The series brought forward, or empty while all are at full strength.
    package let forward: Set<OverlaidSeries>
    /// The lowest and the highest values of the one series brought forward, as the plot writes them; nil with none
    /// or several, or on a plot that writes none.
    let extremes: OverlaidChartOverlay.Extremes?
    /// What VoiceOver says the plot shows: the moment selected, or what the series hold.
    package let spoken: String
    /// The plot as an Audio Graph, whose title VoiceOver names the plot by.
    let audioGraph: AllWeatherAudioGraph
    /// The moment selected, or nil while none is.
    package let selected: PressureMoment?
    /// Moves the selection by what the person did on the plot.
    package let scrub: (TimelineScrub.Action) -> Void
    /// The time the lines' selection stands at, as the screen holds it whenever it is asked, which a
    /// finger on the chart moves.
    package let selection: Binding<Date?>
    /// What VoiceOver offers at the moment selected, or nil for nothing.
    package var action: Action?
    /// Whether the chart takes the height it is offered, its times under the plot included, rather than
    /// the height all the weather's plot has of its own.
    package var fillsHeight = false
    @ScaledMetric(relativeTo: .largeTitle) private var symbolColumn = Self.symbolColumn

    /// How wide the column of symbols past the plot's trailing edge is, at the default text size; it grows
    /// with the largest style.
    package static let symbolColumn: CGFloat = 24

    package var body: some View {
        OverlaidChartMarks(content: content, span: span, marks: marks, forward: forward, fillsHeight: fillsHeight, selection: selection)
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
            .fixedSize(horizontal: false, vertical: !fillsHeight)
            .padding(.trailing, symbolColumn)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(audioGraph.title)
            .accessibilityValue(spoken)
            .accessibilityAdjustableAction(adjust)
            .accessibilityActions {
                if let action {
                    Button(action.name, action: action.perform)
                }
            }
            .accessibilityChartDescriptor(audioGraph)
            .accessibilityIdentifier("allWeatherChart")
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    package func adjust(_ direction: AccessibilityAdjustmentDirection) {
        direction.step(scrub)
    }
}

extension OverlaidChart {
    /// The plot `words` describes, over `period`.
    ///
    /// - Parameters:
    ///   - words: What the plot draws, marks and says, at the moment selected or the newest.
    ///   - period: The period the lines cover, which VoiceOver names.
    ///   - forward: The series brought forward, or empty for none; one the plot doesn't draw is as if it weren't among them.
    ///   - writesExtremes: Whether the plot writes the lowest and highest values of a series brought forward alone.
    ///   - scrub: Moves the selection by what the person did on the plot.
    ///   - selection: The time the selection stands at, as the screen holds it whenever it is asked.
    ///   - action: What VoiceOver offers at the moment selected, or nil for nothing.
    ///   - fillsHeight: Whether the chart takes the height it is offered.
    package init(
        _ words: AllWeatherWords, over period: HistoryPeriod, forward: Set<OverlaidSeries> = [], writesExtremes: Bool = true,
        scrub: @escaping (TimelineScrub.Action) -> Void, selection: Binding<Date?>, action: Action? = nil, fillsHeight: Bool = false
    ) {
        let drawing = words.drawing
        let shown = forward.intersection(drawing.plot.drawn)
        // Of one alone, as each line has its own scale and two lines' figures would stand on each other.
        let alone = writesExtremes && shown.count == 1 ? shown.first : nil
        self.init(
            plot: drawing.plot,
            content: drawing.content,
            span: drawing.span,
            marks: words.marks,
            forward: shown,
            extremes: alone.flatMap(words.extremes),
            spoken: words.spoken,
            audioGraph: AllWeatherAudioGraph(plot: drawing.plot, period: period, timeStyle: drawing.span.timeStyle, formatter: words.formatter),
            selected: words.selected,
            scrub: scrub,
            selection: selection,
            action: action,
            fillsHeight: fillsHeight
        )
    }
}

extension OverlaidChart {
    /// Something VoiceOver offers on the plot, by name.
    package struct Action {
        /// What it is called: "Add a migraine here".
        package let name: String
        /// Does it.
        package let perform: () -> Void

        /// What is called `name` and does `perform`.
        package init(name: String, perform: @escaping () -> Void) {
            self.name = name
            self.perform = perform
        }
    }
}

extension View {
    // Outside the chart, so what a screen draws over the plot by its frame lays out in the chart's own.
    /// Room over this chart for the symbols of `marks`, which stand over the plot while they tell kinds of
    /// pain apart, or they'd cover what is above it.
    package func roomForPainSymbols(of marks: PainMarks) -> some View {
        modifier(PainSymbolRoom(isNeeded: marks.distinguishesKinds))
    }
}

private struct PainSymbolRoom: ViewModifier {
    let isNeeded: Bool
    @ScaledSpacing(.withinItem) private var spacing

    func body(content: Content) -> some View {
        content.padding(.top, isNeeded ? PainMarkStyle.symbolSize + spacing : 0)
    }
}
