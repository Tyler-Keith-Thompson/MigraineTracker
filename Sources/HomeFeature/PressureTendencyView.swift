import DesignSystem
import SwiftUI

/// The pressure's trend under the home screen's reading: an arrow and the trend in large type, the
/// changes under them, and all of it one sentence for VoiceOver.
struct PressureTendencyView: View {
    /// What the view shows and speaks.
    let label: PressureTendencyLabel
    // The same gap as between the reading's lines above it, growing with the text.
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8

    var body: some View {
        VStack(spacing: lineSpacing) {
            HStack(spacing: lineSpacing) {
                if let symbolName = label.symbolName {
                    Image(systemName: symbolName)
                        .accessibilityHidden(true)
                }
                Text(label.title)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.titleBold)
            .foregroundStyle(Color.textPrimary)
            ForEach(label.details, id: \.self) { detail in
                Text(detail)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label.accessibilityLabel)
        .accessibilityIdentifier("pressureTendency")
    }
}
