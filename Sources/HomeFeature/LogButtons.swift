import DesignSystem
import MigraineLog
import SwiftUI

/// The buttons pinned to the bottom of the home screen: a large one that logs the person's main kind
/// of pain with one tap ("I have a migraine", "I have joint pain"), and under it a smaller,
/// full-width "Log another kind of pain", which opens the panel that asks which. Both are off while
/// an entry is being saved or removed.
struct LogButtons: View {
    /// The kind the large button logs.
    let mainKind: PainKind
    /// Whether an entry is being saved or removed.
    let isBusy: Bool
    /// The space between the two buttons.
    let spacing: CGFloat
    /// Logs the main kind.
    let logMainKind: () -> Void
    /// Opens the panel for another kind.
    let openPicker: () -> Void
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title) private var logButtonHeight: CGFloat = 72
    @ScaledMetric(relativeTo: .title2) private var otherKindButtonHeight: CGFloat = 52
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16

    var body: some View {
        VStack(spacing: spacing) {
            mainKindButton
            otherKindButton
        }
    }

    private var mainKindButton: some View {
        Button(action: logMainKind) {
            Text(mainKind.firstPerson)
                .font(.titleBold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: logButtonHeight)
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

    // Smaller and outlined, so the one-tap button stays the one that stands out; full width, so it is
    // easy to hit. Off with the large button, as what it opens logs the same way.
    private var otherKindButton: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button(action: openPicker) {
            Text("Log another kind of pain")
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: otherKindButtonHeight)
                .foregroundStyle(Color.actionSecondary)
                .overlay { shape.strokeBorder(Color.actionSecondary, lineWidth: 2) }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel("Log another kind of pain")
        .accessibilityHint("Asks which kind, then logs it starting now.")
        .accessibilityIdentifier("logOtherKind")
    }
}
