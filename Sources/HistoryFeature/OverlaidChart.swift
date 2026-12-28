import Charts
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
    let audioGraph: OverlaidAudioGraph
    /// The moment selected, or nil while none is.
    let selected: PressureMoment?
    /// Moves the selection by what the person did on the plot.
    let scrub: (TimelineScrub.Action) -> Void
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    // Tall enough for four lines to part, and low enough that the key under it stays on an iPhone's
    // screen. Scaled with the largest style, which grows least, for the same reason.
    @ScaledMetric(relativeTo: .largeTitle) private var compactHeight: CGFloat = 200
    // An iPad's plot is twice as wide or more, where lines this low would read as flat.
    @ScaledMetric(relativeTo: .largeTitle) private var regularHeight: CGFloat = 340
    @ScaledMetric(relativeTo: .largeTitle) private var symbolColumn: CGFloat = 24
    @ScaledSpacing(.withinItem) private var symbolSpacing
    // Fixed, as on the other charts: a mark's symbol stands for its kind, which the key names.
    private let markSize: CGFloat = 10

    var body: some View {
        Chart {
            // First, so the shade lies under everything drawn after it.
            if let start = plot.weather.compactMap(\.forecast.first?.time).min() {
                forecastSpan(from: start)
            }
            ForEach(plot.health, id: \.quantity) { series in
                healthMarks(series)
            }
            ForEach(linesBackToFront, id: \.quantity) { series in
                TimelineLine(
                    segments: series.segments.map { plot.fitted($0, of: series.quantity) },
                    forecast: plot.fitted(series.forecast, of: series.quantity),
                    valueTitle: series.quantity.title,
                    floor: OverlaidPlot.heights.lowerBound,
                    look: look(of: series.quantity)
                )
            }
            // Over the lines, which the person reads around them.
            ForEach(marks.uniqueMarked, id: \.id) { entry in
                painMark(PainMarkStyle(entry.kind.category), at: entry.start)
            }
        }
        .chartXScale(domain: span.domain)
        .chartXSelection(value: TimelineChart.selection(of: selected, scrub: scrub))
        .chartYScale(domain: OverlaidPlot.heights)
        // No figures: the series share the plot's height, not a scale.
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                    .foregroundStyle(Color.hairline)
                if !dynamicTypeSize.isAccessibilitySize, let time = value.as(Date.self) {
                    AxisValueLabel {
                        Text(time.formatted(span.timeStyle))
                            .font(.footnoteRegular)
                            .foregroundStyle(Color.inkMuted)
                    }
                }
            }
        }
        // Over the chart rather than among its marks, so a moment or a series brought forward leaves the
        // chart's content as it is: a change of content around the pain marks can take them with it.
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame.map({ geometry[$0] }) {
                    OverlaidChartOverlay(
                        plot: plot, frame: frame, column: symbolColumn, forward: forward, extremes: extremes,
                        moment: selected?.interval, marked: marks.marked.map(\.start)
                    )
                }
            }
            .allowsHitTesting(false)
        }
        .chartPlotStyle { $0.frame(height: plotHeight) }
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
        // The symbols stand over the plot, so room for them above it, or they'd cover the caption.
        .padding(.top, marks.distinguishesKinds ? markSize + symbolSpacing : 0)
    }

    /// How tall the plot is.
    private var plotHeight: CGFloat {
        horizontalSizeClass == .regular ? regularHeight : compactHeight
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        TimelineChart.adjust(direction, scrub: scrub)
    }

    // The pressure over the others at rest, as it is what the person follows first.
    /// The lines in the order they are drawn, the one that leads last.
    private var linesBackToFront: [WeatherSeries] {
        plot.weather.filter { .weather($0.quantity) != leading } + plot.weather.filter { .weather($0.quantity) == leading }
    }

    /// The series drawn strongest: the one brought forward, or the pressure.
    private var leading: OverlaidSeries {
        forward ?? .weather(.pressure)
    }

    // One fill alone: four over each other would read as mud.
    /// How a line is drawn: thicker and filled while it leads, faded while another series is brought forward.
    private func look(of quantity: WeatherSeries.Quantity) -> TimelineLine.Look {
        let series = OverlaidSeries.weather(quantity)
        return TimelineLine.Look(
            color: series.color.opacity(strength(of: series)), width: series == leading ? 3 : 1.5, isFilled: series == leading
        )
    }

    /// How strong `series` is drawn: full, or faint while another is brought forward.
    private func strength(of series: OverlaidSeries) -> Double {
        forward == nil || forward == series ? 1 : 0.2
    }

    /// Sleep as bars from the plot's foot, or the heart rate variability as levels.
    @ChartContentBuilder private func healthMarks(_ series: HealthSeries) -> some ChartContent {
        let overlaid = OverlaidSeries.health(series.quantity)
        let color = overlaid.color.opacity(strength(of: overlaid))
        ForEach(series.bars(within: span.domain), id: \.start) { bar in
            let height = plot.height(of: bar.value, in: overlaid)
            switch series.quantity {
            case .sleep:
                RectangleMark(
                    xStart: .value("From", bar.start), xEnd: .value("To", bar.end),
                    yStart: .value(overlaid.title, 0), yEnd: .value(overlaid.title, height)
                )
                // See-through behind the lines, until it is what the person looks at.
                .foregroundStyle(color.opacity(forward == overlaid ? 1 : 0.4))
            case .heartRateVariability:
                RuleMark(xStart: .value("From", bar.start), xEnd: .value("To", bar.end), y: .value(overlaid.title, height))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
    }

    /// An entry's dashed line, with its kind's symbol over it once the marks tell kinds apart.
    @ChartContentBuilder private func painMark(_ style: PainMarkStyle, at start: Date) -> some ChartContent {
        let rule = RuleMark(x: .value("Pain", start))
            .foregroundStyle(style.color)
            .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
        if marks.distinguishesKinds {
            // Overflow left alone, as on the other charts, or a symbol near an edge moves the axis's labels.
            rule.annotation(position: .top, spacing: symbolSpacing, overflowResolution: .init(x: .disabled, y: .disabled)) {
                style.symbol
                    .fill(style.color)
                    .frame(width: markSize, height: markSize)
            }
        } else {
            rule
        }
    }

    // Labelled but at the accessibility sizes, where the word would be wider than the span; the caption
    // over the plot says it there.
    /// The span from `start` to the plot's end, shaded as the forecast's.
    @ChartContentBuilder private func forecastSpan(from start: Date) -> some ChartContent {
        let shade = RectangleMark(xStart: .value("Time", start), xEnd: .value("Time", span.domain.upperBound))
            .foregroundStyle(Color.chartForecastSpan)
        if dynamicTypeSize.isAccessibilitySize {
            shade
        } else {
            shade.annotation(position: .overlay, alignment: .topTrailing) {
                Text("Forecast")
                    .font(.footnoteRegular)
                    .foregroundStyle(Color.inkMuted)
                    .padding(.horizontal, .withinItem)
            }
        }
    }
}
