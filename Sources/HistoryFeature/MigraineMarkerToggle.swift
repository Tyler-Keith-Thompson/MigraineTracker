import DesignSystem
import SwiftUI

/// The full-width button that hides the entries marked on the line charts, or shows them again:
/// "Hide migraines" while they show, "Show migraines" while they don't, or "Hide marks" and "Show
/// marks" once the log holds another kind of pain.
///
/// Its words say what a tap does, so VoiceOver reads the same words as the button shows.
struct MigraineMarkerToggle: View {
    /// Whether the line charts mark the migraines.
    @Binding var showsMigraines: Bool
    /// Whether the log holds a kind other than a migraine, which the marks then stand for too.
    let logHoldsOtherKinds: Bool
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        // Outlined like the screen's other lesser actions, so it doesn't outweigh the charts it
        // changes.
        Button {
            showsMigraines.toggle()
        } label: {
            Text(title)
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(Color.actionSecondary)
                .overlay {
                    shape.strokeBorder(Color.actionSecondary, lineWidth: 2)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint("On the pressure charts over time")
        .accessibilityIdentifier("migraineMarkers")
    }

    /// What a tap does: hide the marks while they show, show them while they don't.
    private var title: String {
        switch (showsMigraines, logHoldsOtherKinds) {
        case (true, false): "Hide migraines"
        case (false, false): "Show migraines"
        case (true, true): "Hide marks"
        case (false, true): "Show marks"
        }
    }
}
