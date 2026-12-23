import DesignSystem
import SwiftUI

// One line for what the pressure is doing and will do: the arrow and the last three hours' change,
// then what the forecast says of the day ahead, "↓ -0.05 inHg in 3 h · falling 0.20 by 3:42 AM
// tomorrow". Where the width can't hold both on one line, the forecast goes under the change rather
// than the words wrapping wherever the width runs out. Two elements for VoiceOver, each its own
// sentence, as a reading of the past and a forecast differ in how far to trust them.
/// The pressure's trend under the home screen's reading, with the forecast's day ahead beside it.
struct PressureTrendLine: View {
    /// The trend.
    let tendency: PressureTendencyLabel
    /// The forecast's day ahead, or `nil` while there is none to tell.
    let outlook: PressureOutlookLabel?
    @ScaledSpacing(.withinItem) private var gap

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: gap) {
                trend
                if let outlook {
                    Text("·")
                        .foregroundStyle(Color.inkMuted)
                        .accessibilityHidden(true)
                    forecast(outlook)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: gap) {
                trend
                if let outlook {
                    forecast(outlook)
                }
            }
        }
        .font(.bodyRegular.monospacedDigit())
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Before there is a change to show, why: the words say when the trend will show.
    private var trend: some View {
        VStack(alignment: .leading, spacing: gap) {
            HStack(alignment: .firstTextBaseline, spacing: gap) {
                if let symbolName = tendency.symbolName {
                    Image(systemName: symbolName)
                        .fontWeight(.bold)
                        .foregroundStyle(tendency.tone.color)
                        .accessibilityHidden(true)
                }
                Text(tendency.threeHours ?? tendency.title)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if tendency.threeHours == nil, let waiting = tendency.waiting {
                Text(waiting)
                    .font(.footnoteRegular)
                    .foregroundStyle(Color.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tendency.accessibilityLabel)
        .accessibilityIdentifier("pressureTendency")
    }

    private func forecast(_ outlook: PressureOutlookLabel) -> some View {
        Text(outlook.phrase)
            .foregroundStyle(Color.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(outlook.accessibilityLabel)
            .accessibilityIdentifier("pressureOutlook")
    }
}

extension PressureTendencyLabel.Tone {
    /// The arrow's color: `Color.front`, `Color.amber` or `Color.signal`.
    fileprivate var color: Color {
        switch self {
        case .calm: .front
        case .notable: .amber
        case .strong: .signal
        }
    }
}
