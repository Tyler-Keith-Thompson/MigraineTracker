import DesignSystem
import PressureTimelineModule
import SwiftUI

// Above the chart rather than over it by the finger, as the Stocks app does: a hand dragging along
// the line covers what follows it, and a readout that moves with the finger slips off the screen's
// edge. Its value and time each keep to one line, shrinking rather than wrapping, so the header is
// as tall while scrubbing as at rest and the chart under the finger never moves.
/// The heading over the history screen's chart: its title, then, in large type, the newest value
/// with when it was ("Latest: …"), or, while a moment is selected, that moment's value and time; and, while
/// the chart has something to explain, the button that shows its legend after the title, or at the
/// accessibility text sizes under the time.
struct ChartHeader: View {
    /// The chart's title: "Weather, sea level", "Temperature".
    let title: String
    /// The value shown and when it was, or nil while the chart has nothing to show.
    let reading: Reading?
    /// The button that shows the chart's legend, or nil while there is nothing to explain.
    let legendButton: ChartLegendButton?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var spacing

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ChartTitle(title: title, legendButton: legendButton)
                // The button reaches over the value, which would otherwise take its taps.
                .zIndex(1)
            if let reading {
                VStack(alignment: .leading, spacing: spacing) {
                    Text(reading.value)
                        .font(.screenTitle.monospacedDigit())
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chartHeaderValue")
                    Text(reading.time)
                        .font(.footnoteRegular.monospacedDigit())
                        .foregroundStyle(Color.inkMuted)
                        // Wraps rather than shrinks: at the accessibility sizes a range of hours
                        // with its date is wider than a phone.
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chartHeaderTime")
                }
                .accessibilityElement(children: .combine)
            }
            if dynamicTypeSize.isAccessibilitySize {
                legendButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension ChartHeader {
    /// What the header shows under its title.
    struct Reading: Equatable {
        /// The value with its unit: "29.92 inHg", "Forecast: 29.80 inHg", "68°F", "No reading".
        let value: String
        /// When it was: "Latest: Dec 15, 2026, 3:00 – 4:00 PM", or the moment selected's span.
        let time: String
    }
}
