import DesignSystem
import InsightsModule
import SwiftUI

// A paragraph rather than a card: the summary leads the early look and the episode cards under it are
// the units, so a box around it as well made a wall of frames.
/// The summary of what the latest episodes shared, in body text, and under it how sure it is as a
/// ``CertaintyLabel``, read by VoiceOver as one.
struct WeatherSummaryParagraph: View {
    /// The summary, in the writer's words.
    let summary: String
    /// How sure it is, in words.
    let certainty: String
    /// How sure it is, which colors the label.
    let level: Certainty
    @ScaledSpacing(.betweenItems) private var spacing

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(summary)
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
            CertaintyLabel(words: certainty, certainty: level)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
