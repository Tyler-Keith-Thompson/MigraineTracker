import DesignSystem
import PressureTimelineModule
import SwiftUI

/// One weather band's plot in the chart of all the weather: its line and forecast, drawn, selected, read
/// and played as every band is (``BandChart``).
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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    // Four bands and their labels stand on an iPhone's screen together at the default size. Scaled
    // with the largest style, which grows least, so the axis labels have room at the accessibility
    // sizes and a band still leaves its neighbours on the screen.
    @ScaledMetric(relativeTo: .largeTitle) private var compactHeight: CGFloat = 72
    // An iPad's plots are three times as wide, where a line this low would read as flat.
    @ScaledMetric(relativeTo: .largeTitle) private var regularHeight: CGFloat = 104

    var body: some View {
        let values = (band.segments.flatMap(\.self) + band.forecast).paddedRange
        BandChart(
            values: values,
            // The line's own lowest and highest rather than round numbers, of which a band this low
            // may hold one or none: the two say its scale and what it reached.
            axisValues: band.extremes,
            axisLabel: band.axisLabel,
            span: span,
            showsTimes: showsTimes,
            plotHeight: horizontalSizeClass == .regular ? regularHeight : compactHeight,
            spoken: spoken,
            selected: selected,
            scrub: scrub,
            addMigraine: addMigraine,
            audioGraph: TimelineAudioGraph(
                segments: band.segments, forecast: band.forecast, valueTitle: band.quantity.title, spokenValue: band.spokenValue,
                name: band.spokenName, summary: band.summary, timeStyle: span.timeStyle, period: period
            ),
            identifier: band.quantity.identifier
        ) {
            TimelineLine(segments: band.segments, forecast: band.forecast, valueTitle: band.quantity.title, floor: values.lowerBound)
        }
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        TimelineChart.adjust(direction, scrub: scrub)
    }
}
