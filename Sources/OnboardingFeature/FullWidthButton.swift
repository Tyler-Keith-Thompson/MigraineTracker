import DesignSystem
import SwiftUI

/// A button as wide as the screen, with large bold words, easy to hit at any text size.
struct FullWidthButton: View {
    /// How strongly the button stands out: the one way on, or the ways aside.
    enum Prominence {
        case primary
        case secondary
    }

    let title: String
    let hint: String
    let prominence: Prominence
    let action: () -> Void

    var body: some View {
        switch prominence {
        case .primary:
            // The prominent style draws its label in white, which the text color must not override.
            button
                .buttonStyle(.borderedProminent)
                .tint(Color.actionPrimary)
        case .secondary:
            button
                .buttonStyle(.bordered)
                .tint(Color.textPrimary)
        }
    }

    private var button: some View {
        Button(action: action) {
            Text(title)
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .controlSize(.extraLarge)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }
}
