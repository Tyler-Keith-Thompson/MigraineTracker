import Charts
import DesignSystem
import Foundation
import HealthTimelineModule
import PressureTimelineModule
import SwiftUI

/// One Health band's plot under the weather's: for sleep a bar a night, from when it began to when it
/// ended, as tall as the hours asleep; for heart rate variability a level across each day; by the week,
/// a bar or a level across each week. Nothing stands where nothing was recorded.
///
/// It is selected, read and played as a weather band is (``BandChart``).
struct HealthBandChart: View {
    /// The band to draw.
    let band: HealthBand
    /// The times every band spans, and how the axis writes them.
    let span: TimelineSpan
    /// The period the bands cover, which VoiceOver names.
    let period: HistoryPeriod
    /// Whether the times are written under this band, the last one.
    let showsTimes: Bool
    /// What VoiceOver says the band shows: the moment selected, or what it holds.
    let spoken: String
    /// What VoiceOver says the band holds, whatever is selected, for the Audio Graph.
    let summary: String
    /// The locale the values are written in.
    let locale: Locale
    /// The moment selected, or nil while none is.
    let selected: PressureMoment?
    /// Moves the selection by what the person did on the chart.
    let scrub: (TimelineScrub.Action) -> Void
    /// Adds a migraine at a moment, or nil while none can be added.
    let addMigraine: MomentAdder?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    // Lower than the weather's: a night or a day is read off the label, and the band shows which stood
    // out, so six bands ask for little more of a phone's screen than four.
    @ScaledMetric(relativeTo: .largeTitle) private var compactHeight: CGFloat = 52
    @ScaledMetric(relativeTo: .largeTitle) private var regularHeight: CGFloat = 76

    var body: some View {
        let quantity = band.quantity
        let axisLabel: (Double) -> String = { quantity.axisLabel($0, locale: locale) }
        let spokenValue: (Double) -> String = { quantity.spoken($0, locale: locale) }
        BandChart(
            values: band.values,
            axisValues: band.axisValues(locale: locale),
            axisLabel: axisLabel,
            span: span,
            showsTimes: showsTimes,
            plotHeight: horizontalSizeClass == .regular ? regularHeight : compactHeight,
            spoken: spoken,
            selected: selected,
            scrub: scrub,
            addMigraine: addMigraine,
            audioGraph: TimelineAudioGraph(
                segments: [band.points], forecast: [], valueTitle: quantity.title, spokenValue: spokenValue,
                name: quantity.title, summary: summary, timeStyle: span.timeStyle, period: period, isContinuous: false
            ),
            identifier: quantity.identifier
        ) {
            ForEach(bars, id: \.start) { bar in
                if quantity == .sleep {
                    // See-through, so an entry's line and the moment's, drawn behind the bands, show
                    // through it, as they do through the fill under a weather line.
                    RectangleMark(
                        xStart: .value("From", bar.start), xEnd: .value("To", bar.end),
                        yStart: .value(quantity.title, 0), yEnd: .value(quantity.title, bar.value)
                    )
                    .foregroundStyle(Color.front.opacity(0.28))
                }
                // The value itself in the line's full color, which the fill is too faint to carry.
                RuleMark(xStart: .value("From", bar.start), xEnd: .value("To", bar.end), y: .value(quantity.title, bar.value))
                    .foregroundStyle(Color.front)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
    }

    /// Steps the selection a moment on for VoiceOver's swipe up, or back for its swipe down.
    func adjust(_ direction: AccessibilityAdjustmentDirection) {
        TimelineChart.adjust(direction, scrub: scrub)
    }

    // Held to the plots' own times, as Swift Charts draws past them, and the marks can be a reading
    // older than the axis while the screen reads them again. A week's bar stands in from its week's ends,
    // or the bars of a run of weeks would read as one shape.
    /// Each mark's part of the plot and its value.
    var bars: [Bar] {
        band.marks.compactMap { mark in
            guard let drawn = mark.drawn?.intersection(with: DateInterval(start: span.domain.lowerBound, end: span.domain.upperBound)),
                  drawn.duration > 0
            else { return nil }
            let inset = band.timeline.grain == .week && band.quantity == .sleep ? drawn.duration / 10 : 0
            return Bar(start: drawn.start.addingTimeInterval(inset), end: drawn.end.addingTimeInterval(-inset), value: mark.value)
        }
    }

    /// One bar or level.
    struct Bar: Equatable {
        let start: Date
        let end: Date
        let value: Double
    }
}
