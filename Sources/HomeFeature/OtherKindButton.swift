import DesignSystem
import SwiftUI

// Smaller and outlined, so the one-tap button stays the one that stands out; full width, so it is
// easy to hit. Off with the large button, as what it opens logs the same way.
/// The full-width "Log another kind of pain" button, which opens the panel that asks which kind.
/// Off while an entry is being saved or removed.
struct OtherKindButton: View {
    /// Whether an entry is being saved or removed.
    let isBusy: Bool
    /// Opens the panel for another kind.
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var height: CGFloat = 52
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        Button(action: action) {
            Text("Log another kind of pain")
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: height)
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
