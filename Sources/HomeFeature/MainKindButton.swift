import DesignSystem
import MigraineLog
import SwiftUI

/// The large button pinned to the bottom of the home screen that logs the person's main kind of pain
/// with one tap: "I have a migraine", "I have joint pain". Off while an entry is being saved or
/// removed.
struct MainKindButton: View {
    /// The kind the button logs.
    let mainKind: PainKind
    /// Whether an entry is being saved or removed.
    let isBusy: Bool
    /// Logs the main kind.
    let action: () -> Void
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title) private var height: CGFloat = 72

    var body: some View {
        Button(action: action) {
            Text(mainKind.firstPerson)
                .font(.titleBold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: height)
        }
        // The prominent style draws its label in white, which the text color must not override.
        .buttonStyle(.borderedProminent)
        .tint(Color.actionPrimary)
        .controlSize(.extraLarge)
        .disabled(isBusy)
        .accessibilityLabel(mainKind.firstPerson)
        .accessibilityHint("Logs it, starting now.")
        .accessibilityIdentifier("logMigraine")
    }
}
