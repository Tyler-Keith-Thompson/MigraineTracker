import AllWeatherChart
import DesignSystem
import SwiftUI

/// The text button that hides the entries marked on the line charts, or shows them again:
/// "Hide migraines" while they show, "Show migraines" while they don't, or "Hide marks" and "Show
/// marks" once the log holds another kind of pain.
///
/// Its words say what a tap does, so VoiceOver reads the same words as the button shows.
struct MigraineMarkerToggle: View {
    /// Whether the line charts mark the migraines.
    @Binding var showsMigraines: Bool
    /// Whether the log holds a kind other than a migraine, which the marks then stand for too.
    let logHoldsOtherKinds: Bool

    var body: some View {
        // The words alone, so it doesn't outweigh the chart it changes or the choices above it; at the
        // leading edge, the screen's one edge.
        Button {
            showsMigraines.toggle()
        } label: {
            Text(title)
        }
        .buttonStyle(.leadingText)
        .accessibilityLabel(title)
        .accessibilityHint("On the chart over time")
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
