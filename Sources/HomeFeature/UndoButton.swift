import DesignSystem
import MigraineLog
import SwiftUI

/// The home screen's Undo button, which removes the entry just logged.
///
/// Outlined rather than filled, so it reads as lesser than the button that logs with one tap, pinned
/// below it. The whole width is the target.
struct UndoButton: View {
    /// The kind of pain the entry Undo removes is, which VoiceOver names.
    let kind: PainKind
    /// What a tap does.
    let action: () -> Void
    // Well over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title) private var minimumHeight: CGFloat = 60
    @ScaledMetric(relativeTo: .title) private var cornerRadius: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        Button(action: action) {
            Text("Undo")
                .font(.titleBold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: minimumHeight)
                .foregroundStyle(Color.actionSecondary)
                .overlay {
                    shape.strokeBorder(Color.actionSecondary, lineWidth: 2)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Undo the \(kind.name) just logged")
        .accessibilityIdentifier("undoMigraine")
    }
}
