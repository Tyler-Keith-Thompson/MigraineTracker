import AllWeatherChart
import DesignSystem
import MigraineLog
import PressureTimelineModule
import SwiftUI

// Once the log holds another kind, a line a kind, each after its symbol in its kind's color, as
// the list and the key show it, the words in the text's own shade, which every marker color
// can't match for contrast. A log of migraines alone keeps its one line in the migraines' red.
/// The entries that started in the moment of the callout.
struct StartedEntries: View {
    /// The moment selected.
    let moment: PressureMoment
    /// How the moment is written.
    let formatter: MomentFormatter
    @ScaledSpacing(.withinItem) private var lineSpacing

    var body: some View {
        let lines = formatter.logHoldsOtherKinds ? formatter.startedLines(of: moment) : []
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: lineSpacing) {
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: lineSpacing) {
                        PainMarkSymbol(style: PainMarkStyle(line.kind.category))
                        Text(line.words)
                            .font(.footnoteRegular)
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .passingThrough()
            .accessibilityIdentifier("momentStarted")
        } else {
            Text(formatter.migraines(of: moment))
                .font(.footnoteRegular)
                .foregroundStyle(moment.migraines.isEmpty ? Color.inkMuted : Color.signal)
                .fixedSize(horizontal: false, vertical: true)
                .passingThrough()
        }
    }
}

// Hidden from VoiceOver as well as from touches: the chart's value already says the moment in full,
// every series' reading and what started in it, so the callout's words would be heard twice.
// Rejected: the callout as one element labelled with the moment (its buttons then reached only as
// custom actions, which Voice Control and Full Keyboard Access don't offer), and turning off hit
// testing on the whole callout (its buttons with it).
extension View {
    /// This part of the callout with touches passing through it to the chart under it, and hidden
    /// from VoiceOver, which hears the moment as the chart's value.
    func passingThrough() -> some View {
        allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
