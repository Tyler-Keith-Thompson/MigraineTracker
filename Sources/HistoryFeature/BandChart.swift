import Charts
import DesignSystem
import PressureTimelineModule
import SwiftUI

/// The plot of one band of all the weather, whatever its marks: over the time every band spans, with an
/// axis of its own, whose labels take the same width in every band so the plots line up.
///
/// The entries' marks, the forecast's shade and the moment's rule aren't here: ``AllWeatherMarks`` draws
/// one of each behind every band. A finger dragged along the plot selects the moment under it on every
/// band. VoiceOver reads the plot as one element, steps the moment with a swipe up or down, and plays it
/// as an Audio Graph.
struct BandChart<Marks: ChartContent>: View {
    /// The values the vertical axis spans.
    let values: ClosedRange<Double>
    /// The values the vertical axis writes.
    let axisValues: [Double]
    /// How the vertical axis writes a value.
    let axisLabel: (Double) -> String
    /// The times every band spans, and how the axis writes them.
    let span: TimelineSpan
    /// Whether the times are written under this band, the last one drawn.
    let showsTimes: Bool
    /// How tall the plot is.
    let plotHeight: CGFloat
    /// What VoiceOver says the band shows: the moment selected, or what the band holds.
    let spoken: String
    /// The moment selected, or nil while none is.
    let selected: PressureMoment?
    /// Moves the selection by what the person did on the chart.
    let scrub: (TimelineScrub.Action) -> Void
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    /// The band as an Audio Graph, whose name and period VoiceOver names the band by.
    let audioGraph: TimelineAudioGraph
    /// The accessibility identifier tests find the band by.
    let identifier: String
    /// What the band draws.
    @ChartContentBuilder let marks: Marks
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // As wide as "29.92" in the axis's font, the widest any band writes, so every plot ends at the
    // same x whatever its own labels are.
    @ScaledMetric(relativeTo: .footnote) private var axisWidth: CGFloat = 40

    var body: some View {
        Chart {
            marks
        }
        .chartXScale(domain: span.domain)
        .chartXSelection(value: TimelineChart.selection(of: selected, scrub: scrub))
        .chartYScale(domain: values)
        // Where the plot stands among the bands, for what is drawn behind them all.
        .chartBackground { proxy in
            GeometryReader { geometry in
                Color.clear.preference(key: BandFramesKey.self, value: BandFrames(plots: plotFrame(proxy, in: geometry)))
            }
        }
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                    .foregroundStyle(Color.hairline)
                if showsTimes, !dynamicTypeSize.isAccessibilitySize, let time = value.as(Date.self) {
                    AxisValueLabel {
                        Text(time.formatted(span.timeStyle))
                            .font(.footnoteRegular)
                            .foregroundStyle(Color.inkMuted)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: axisValues) { value in
                AxisGridLine()
                    .foregroundStyle(Color.hairline)
                if let number = value.as(Double.self) {
                    AxisValueLabel {
                        Text(axisLabel(number))
                            .font(.footnoteRegular.monospacedDigit())
                            .foregroundStyle(Color.inkMuted)
                            // Never wrapped mid-number: a wider one runs into the margin instead.
                            .fixedSize()
                            .frame(width: axisWidth, alignment: .leading)
                    }
                }
            }
        }
        // The plot's height rather than the chart's, so the band that writes the times is as tall as
        // the others.
        .chartPlotStyle { $0.frame(height: plotHeight) }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(audioGraph.name) over time, \(audioGraph.period.span)")
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction { TimelineChart.adjust($0, scrub: scrub) }
        .accessibilityActions {
            if let selected, !selected.isForecast, let addMigraine {
                Button(addMigraine.words(at: selected)) {
                    addMigraine.add(selected)
                }
            }
        }
        .accessibilityChartDescriptor(audioGraph)
        .accessibilityIdentifier(identifier)
    }

    /// The frame of the plot `proxy` lays out within `geometry`, among the bands.
    private func plotFrame(_ proxy: ChartProxy, in geometry: GeometryProxy) -> CGRect? {
        let origin = geometry.frame(in: .named(BandFramesKey.space)).origin
        return proxy.plotFrame.map { geometry[$0].offsetBy(dx: origin.x, dy: origin.y) }
    }
}
