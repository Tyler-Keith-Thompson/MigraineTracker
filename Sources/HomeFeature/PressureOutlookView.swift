import DesignSystem
import SwiftUI

/// The forecast's day ahead under the home screen's trend: "Forecast" over the change and when, or
/// that it stays steady, in large type, and all of it one sentence for VoiceOver.
struct PressureOutlookView: View {
    /// What the view shows and speaks.
    let label: PressureOutlookLabel
    // The same gap as between the trend's lines above it, growing with the text.
    @ScaledMetric(relativeTo: .body) private var lineSpacing: CGFloat = 8

    var body: some View {
        VStack(spacing: lineSpacing) {
            Text("Forecast")
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
            Text(label.title)
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label.accessibilityLabel)
        .accessibilityIdentifier("pressureOutlook")
    }
}
