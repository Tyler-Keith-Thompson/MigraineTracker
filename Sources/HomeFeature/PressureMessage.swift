import DesignSystem
import SwiftUI

/// What the home screen says in the pressure's place when it has no reading to show: a title in
/// large type and a line under it, read by VoiceOver as one item.
struct PressureMessage: View {
    /// What happened, in a few words.
    let title: String
    /// What it means, or what the person can do.
    let detail: String
    @ScaledMetric(relativeTo: .title) private var messageSpacing: CGFloat = 12

    var body: some View {
        VStack(spacing: messageSpacing) {
            Text(title)
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pressure")
    }
}
