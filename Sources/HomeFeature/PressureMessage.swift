import DesignSystem
import SwiftUI

/// What the home screen says in the pressure's place when it has no reading to show: a title in
/// large type and a note under it, read by VoiceOver as one item.
struct PressureMessage: View {
    /// What happened, in a few words.
    let title: String
    /// What it means, or what the person can do.
    let detail: String
    @ScaledSpacing(.withinItem) private var lineSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            Text(title)
                .font(.sectionHeading)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            InlineNote(detail)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pressure")
    }
}
