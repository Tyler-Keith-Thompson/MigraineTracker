import DesignSystem
import InsightsModule
import SwiftUI

// RiskBadge's idea at a quieter size: the words say how sure, a symbol whose shape differs by level
// repeats them, and the color only repeats them again. The app's blue for some evidence and a strong
// pattern; amber for an early sign and too early to tell, which ask the person to hold the sentence
// above loosely. A rounded rectangle rather than a capsule: "too early to tell; 3 migraines are not a
// pattern yet" wraps, and a capsule's ends would curve into its words.
/// How sure a pattern, a summary or a hunch is: its words beside a symbol (above them at the
/// accessibility text sizes), in the front blue or amber on a faint fill of the same color.
struct CertaintyLabel: View {
    /// How sure, in words: "How sure: early sign".
    let words: String
    /// How sure, which picks the symbol and the color.
    let certainty: Certainty
    @ScaledSpacing(.withinItem) private var spacing
    @ScaledSpacing(.withinItem) private var verticalPadding
    @ScaledSpacing(.betweenItems) private var horizontalPadding
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        layout {
            Image(systemName: certainty.symbolName)
                .accessibilityHidden(true)
            Text(words)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.bodyRegular.weight(.semibold))
        .foregroundStyle(certainty.isSettled ? Color.front : Color.amber)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background(shape.fill(certainty.isSettled ? Color.frontTint : Color.amberTint))
    }

    // At the accessibility text sizes the symbol goes above the words, as RiskBadge's does, so the
    // words keep the width rather than breaking inside one.
    private var layout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: spacing))
    }
}

extension Certainty {
    /// Whether the pattern has some evidence behind it or more, which the label shows in the front blue.
    fileprivate var isSettled: Bool {
        switch self {
        case .strongPattern, .someEvidence: true
        case .earlySign, .tooEarlyToTell: false
        }
    }

    /// The SF Symbol beside the words, its shape apart for each level.
    fileprivate var symbolName: String {
        switch self {
        case .strongPattern: "checkmark.seal.fill"
        case .someEvidence: "checkmark.circle"
        case .earlySign: "circle.dashed"
        case .tooEarlyToTell: "hourglass"
        }
    }
}
