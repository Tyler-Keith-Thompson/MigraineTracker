import DesignSystem
import SwiftUI

// The home screen has a button of its own like this one. Written again rather than shared: the only
// module both screens build on that holds views is DesignSystem, which holds tokens, not controls,
// and each screen's button says which migraine it takes back in words of its own.
/// The history screen's Undo button, which removes the migraine just added.
///
/// Outlined rather than filled, so it reads as lesser than the button that added the migraine. The
/// whole width is the target.
struct UndoButton: View {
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
        .accessibilityLabel("Undo the migraine just added")
        .accessibilityIdentifier("undoAddedMigraine")
    }
}
