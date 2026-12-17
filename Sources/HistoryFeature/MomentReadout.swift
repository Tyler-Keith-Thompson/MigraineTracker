import BarometerService
import DesignSystem
import PressureTimelineModule
import SwiftUI

/// What the history screen's line charts show at the moment selected on them, in large type: when
/// it was, each source's pressure there and its change over the three hours before, the migraines
/// that started in it, and a button that clears the selection; or, with none selected, how to pick
/// one, over the same rows with dashes, so the charts don't move when a finger touches down.
///
/// It plays a haptic each time the scrub's pulse changes: a light tick for a move into another
/// moment, a stronger tap for one holding a migraine or a break in a line. The pulse changes only
/// under a finger (``TimelineScrub``), so nothing plays when VoiceOver steps or the selection is
/// cleared, and the system's own haptics setting applies.
struct MomentReadout: View {
    /// The moment selected, or nil while none is.
    let moment: PressureMoment?
    /// The sources the rows name, in order, for the rows shown while no moment is selected.
    let sources: [PressureSource]
    /// The haptics the scrub has called for, which the feedback plays on each change of.
    let pulse: TimelineScrub.Pulse
    /// How the moment is written.
    let formatter: MomentFormatter
    /// Clears the selection.
    let clear: () -> Void
    @ScaledMetric(relativeTo: .title2) private var lineSpacing: CGFloat = 4
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56
    private let padding: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text(moment.map { formatter.time(of: $0) } ?? "Touch and slide along a chart to see any time")
                .font(.title2Bold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(sources, id: \.self) { source in
                row(source, reading: moment?.readings.first { $0.source == source })
            }
            Text(moment.map(formatter.migraines(of:)) ?? "Migraines: —")
                .font(.title2Regular)
                .foregroundStyle(moment?.migraines.isEmpty == false ? Color.chartMarker : Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            clearButton
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            shape.strokeBorder(Color.textSecondary, lineWidth: 1)
        }
        // VoiceOver reads the moment through each chart's value as it steps, so the rows here read
        // the same words in their own order for a person who swipes past the charts.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("momentReadout")
        .sensoryFeedback(trigger: pulse) { _, new in
            new.feedback.map(\.sensoryFeedback)
        }
    }

    private func row(_ source: PressureSource, reading: PressureMoment.Reading?) -> some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text(source.readoutTitle)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
            Text(reading.map(formatter.pressure(of:)) ?? "—")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
            Text(reading.map(formatter.change(of:)) ?? "Change over 3 hours: —")
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    // Off rather than gone while nothing is selected, so the readout keeps its height; in the
    // secondary text's shade then rather than faded, which keeps it to the contrast text needs.
    private var clearButton: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let color = moment == nil ? Color.textSecondary : Color.actionSecondary
        return Button(action: clear) {
            Text("Clear the time")
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(color)
                .overlay {
                    shape.strokeBorder(color, lineWidth: 2)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(moment == nil)
        .accessibilityLabel("Clear the time")
        .accessibilityHint("Takes the selection off the pressure charts")
        .accessibilityIdentifier("clearMoment")
    }
}

extension PressureMoment.Feedback {
    /// The platform haptic the feedback plays as: a selection tick, or a medium impact.
    fileprivate var sensoryFeedback: SensoryFeedback {
        switch self {
        case .selection: .selection
        case .impact: .impact(weight: .medium)
        }
    }
}
