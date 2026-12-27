import DesignSystem
import PressureTimelineModule
import SwiftUI

// Above the chart rather than over it by the finger, as the Stocks app does: a hand dragging along
// the line covers what follows it, and a readout that moves with the finger slips off the screen's
// edge. Its value and time each keep to one line, shrinking rather than wrapping, so the header is
// as tall while scrubbing as at rest and the chart under the finger never moves.
/// The heading over the history screen's chart: its title, then, in large type, the newest value
/// with when it was ("Latest: …"), or, while a moment is selected, that moment's value and time.
struct ChartHeader: View {
    /// The chart's title: "Weather, sea level", "Temperature".
    let title: String
    /// The value shown and when it was, or nil while the chart has nothing to show.
    let reading: Reading?
    @ScaledSpacing(.withinItem) private var spacing

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(title)
                .font(.bodyEmphasized)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let reading {
                VStack(alignment: .leading, spacing: spacing) {
                    if let value = reading.value {
                        Text(value)
                            .font(.screenTitle.monospacedDigit())
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("chartHeaderValue")
                    }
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension ChartHeader {
    /// What the header shows under its title.
    struct Reading: Equatable {
        /// The value with its unit: "29.92 inHg", "Forecast: 29.80 inHg", "68°F", "No reading"; nil
        /// over the bands of all the weather, whose labels say each one's own.
        let value: String?
        /// When it was: "Latest: Dec 15, 2026, 3:00 – 4:00 PM", or the moment selected's span.
        let time: String
    }
}

extension PressureMoment.Feedback {
    /// The platform haptic the feedback plays as: a selection tick, or a medium impact.
    var sensoryFeedback: SensoryFeedback {
        switch self {
        case .selection: .selection
        case .impact: .impact(weight: .medium)
        }
    }
}
