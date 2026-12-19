import DesignSystem
import SwiftUI

/// One pattern: its sentence in large text, and under it how sure it is, read by VoiceOver as one.
struct PatternCard: View {
    /// The pattern in one sentence.
    let sentence: String
    /// How sure it is, in words.
    let certainty: String
    @ScaledMetric(relativeTo: .title2) private var spacing: CGFloat = 8
    @ScaledMetric(relativeTo: .title2) private var padding: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(sentence)
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(certainty)
                .font(.title2Bold)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.textSecondary, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}
