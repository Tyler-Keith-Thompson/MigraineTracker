import Charts
import DesignSystem
import PressureTimelineModule
import SwiftUI

/// One band's plot in the chart of all the weather: its line and forecast over the time every band
/// spans, with an axis of its own, whose labels take the same width in every band so the plots line up.
///
/// The marks, the forecast's shade and the moment's rule aren't here: ``AllWeatherMarks`` draws one of
/// each behind every band. A finger dragged along the plot selects the moment under it on every band.
/// VoiceOver reads the plot as one element, steps the moment with a swipe up or down, and plays the
/// line as an Audio Graph.
struct WeatherBandChart: View {
    /// The band to draw.
    let band: WeatherBand
    /// The times every band spans, and how the axis writes them.
    let span: TimelineSpan
    /// The period the bands cover, which VoiceOver names.
    let period: HistoryPeriod
    /// Whether the times are written under this band, the last one drawn.
    let showsTimes: Bool
    /// What VoiceOver says the band shows: the moment selected, or what the line holds.
    let spoken: String
    /// The moment selected, or nil while none is.
    let selected: PressureMoment?
    /// Moves the selection by what the person did on the chart.
    let scrub: (TimelineScrub.Action) -> Void
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    // Four bands and their labels stand on an iPhone's screen together at the default size. Scaled
    // with the largest style, which grows least, so the axis labels have room at the accessibility
    // sizes and a band still leaves its neighbours on the screen.
    @ScaledMetric(relativeTo: .largeTitle) private var compactHeight: CGFloat = 72
    // An iPad's plots are three times as wide, where a line this low would read as flat.
    @ScaledMetric(relativeTo: .largeTitle) private var regularHeight: CGFloat = 104
    // As wide as "29.92" in the axis's font, the widest any band writes, so every plot ends at the
    // same x whatever its own labels are.
    @ScaledMetric(relativeTo: .footnote) private var axisWidth: CGFloat = 40

    var body: some View {
        let values = (band.segments.flatMap(\.self) + band.forecast).paddedRange
        Chart {
            TimelineLine(segments: band.segments, forecast: band.forecast, valueTitle: band.quantity.title, floor: values.lowerBound)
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
            // The line's own lowest and highest rather than round numbers, of which a band this low
            // may hold one or none: the two say its scale and what it reached.
            AxisMarks(values: band.extremes) { value in
                AxisGridLine()
                    .foregroundStyle(Color.hairline)
                if let number = value.as(Double.self) {
                    AxisValueLabel {
                        Text(band.axisLabel(number))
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
        .chartPlotStyle { $0.frame(height: horizontalSizeClass == .regular ? regularHeight : compactHeight) }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(band.spokenName) over time, \(period.span)")
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction(adjust)
        .accessibilityActions {
            if let selected, !selected.isForecast, let addMigraine {
                Button(addMigraine.words(at: selected)) {
                    addMigraine.add(selected)
                }
            }
        }
        .accessibilityChartDescriptor(TimelineAudioGraph(
            segments: band.segments, forecast: band.forecast, valueTitle: band.quantity.title, spokenValue: band.spokenValue,
            name: band.spokenName, summary: band.summary, timeStyle: span.timeStyle, period: period
        ))
        .accessibilityIdentifier(band.quantity.identifier)
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        TimelineChart.adjust(direction, scrub: scrub)
    }

    /// The frame of the plot `proxy` lays out within `geometry`, among the bands.
    private func plotFrame(_ proxy: ChartProxy, in geometry: GeometryProxy) -> CGRect? {
        let origin = geometry.frame(in: .named(BandFramesKey.space)).origin
        return proxy.plotFrame.map { geometry[$0].offsetBy(dx: origin.x, dy: origin.y) }
    }
}
