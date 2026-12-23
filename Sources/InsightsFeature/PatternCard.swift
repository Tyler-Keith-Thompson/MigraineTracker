import DesignSystem
import InsightsModule
import SwiftUI

/// One pattern in a card: its sentence, and under it how sure it is as a ``CertaintyLabel``, read by
/// VoiceOver as one.
struct PatternCard: View {
    /// The pattern in one sentence.
    let sentence: String
    /// How sure it is, in words.
    let certainty: String
    /// How sure it is, which colors the label.
    let level: Certainty
    @ScaledSpacing(.betweenItems) private var spacing

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: spacing) {
                Text(sentence)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                CertaintyLabel(words: certainty, certainty: level)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
