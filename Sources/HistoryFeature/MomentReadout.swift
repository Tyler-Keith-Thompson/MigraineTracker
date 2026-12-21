import BarometerService
import DesignSystem
import MigraineLog
import PressureTimelineModule
import SwiftUI

/// What the history screen's line charts show at the moment selected on them, in large type: when
/// it was, each source's pressure there and its change over the three hours before, the weather's
/// temperature and humidity there, the US Air Quality Index there with its EPA category, the
/// entries the filter shows that started in it (once the log holds a kind other than a migraine, a
/// line a kind after its symbol in its color), a button that adds a migraine there and one that
/// clears the selection (in a moment still to come, the forecast's pressure, written as the
/// forecast's, and no button to add a migraine); or, with none selected, how to pick one, over the same rows with dashes
/// and both buttons off, so the charts don't move when a finger touches down.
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
    /// The conditions the rows under the sources' name, in order, for the rows shown while no moment
    /// is selected.
    let conditions: [ConditionTimeline.Condition]
    /// The haptics the scrub has called for, which the feedback plays on each change of.
    let pulse: TimelineScrub.Pulse
    /// How the moment is written.
    let formatter: MomentFormatter
    /// Asks when a migraine added at the moment started, or nil while none can be added: no moment
    /// is selected, or a migraine is being saved or removed.
    let addMigraine: (() -> Void)?
    /// Clears the selection.
    let clear: () -> Void
    @ScaledMetric(relativeTo: .title2) private var lineSpacing: CGFloat = 4
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var symbolSpacing: CGFloat = 8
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
                row(source, reading: reading(of: source))
            }
            ForEach(conditions, id: \.self) { condition in
                row(condition, reading: moment?.conditions.first { $0.condition == condition })
            }
            started
            addButton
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

    // Once the log holds another kind, a line a kind, each after its symbol in its kind's color, as
    // the list and the key show it, the words in the text's own shade, which every marker color
    // can't match for contrast; VoiceOver reads them as the one sentence the charts say. A log of
    // migraines alone keeps its one line in the migraines' red.
    /// The entries that started in the moment, or what the filter shows while none is selected.
    @ViewBuilder private var started: some View {
        let lines = formatter.logHoldsOtherKinds ? moment.map(formatter.startedLines(of:)) ?? [] : []
        if let moment, !lines.isEmpty {
            VStack(alignment: .leading, spacing: lineSpacing) {
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: symbolSpacing) {
                        PainMarkSymbol(style: PainMarkStyle(line.kind.category))
                        Text(line.words)
                            .font(.title2Regular)
                            .foregroundStyle(Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(formatter.migraines(of: moment))
            .accessibilityIdentifier("momentStarted")
        } else {
            Text(moment.map(formatter.migraines(of:)) ?? formatter.noMomentStarted)
                .font(.title2Regular)
                .foregroundStyle(moment?.migraines.isEmpty == false ? Color.chartMarker : Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // A moment in the forecast holds the forecast's pressure, not the weather's, so the weather's row
    // shows it, written as the forecast's.
    /// What `source`'s row shows of the moment: its reading, or for the weather in a moment in the
    /// forecast, the forecast's; `nil` while no moment is selected.
    private func reading(of source: PressureSource) -> PressureMoment.Reading? {
        guard let moment else { return nil }
        let shown = source == .weather && moment.isForecast ? PressureSource.forecast : source
        return moment.readings.first { $0.source == shown }
    }

    private func row(_ source: PressureSource, reading: PressureMoment.Reading?) -> some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text(source.readoutTitle(barometerIsOnThisDevice: formatter.barometerIsOnThisDevice, deviceName: formatter.deviceName))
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

    private func row(_ condition: ConditionTimeline.Condition, reading: PressureMoment.ConditionReading?) -> some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text(condition.title)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
            Text(reading.map(formatter.value(of:)) ?? "—")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    // Filled, as what a person scrubs to a moment for once they remember a migraine there; off
    // rather than gone while it can't add, for the same reason as Clear, and then outlined in the
    // secondary text's shade as Clear is, since the system's faded fill falls short of the contrast
    // text needs.
    // Gone rather than off at a moment still to come, where a migraine can't have started.
    @ViewBuilder private var addButton: some View {
        if moment?.isForecast == true {
            EmptyView()
        } else if let addMigraine {
            Button(action: addMigraine) {
                addLabel
            }
            // The prominent style draws its label in white, which the text color must not override.
            .buttonStyle(.borderedProminent)
            .tint(Color.actionPrimary)
            .accessibilityLabel("Add a migraine here")
            .accessibilityHint("Asks when the migraine started, starting at the time selected")
            .accessibilityIdentifier("addMigraine")
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius)
            Button { } label: {
                addLabel
                    .foregroundStyle(Color.textSecondary)
                    .overlay {
                        shape.strokeBorder(Color.textSecondary, lineWidth: 2)
                    }
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .disabled(true)
            .accessibilityLabel("Add a migraine here")
            .accessibilityHint("Select a time on a chart first")
            .accessibilityIdentifier("addMigraine")
        }
    }

    private var addLabel: some View {
        Text("Add a migraine here")
            .font(.title2Bold)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: buttonHeight)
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
