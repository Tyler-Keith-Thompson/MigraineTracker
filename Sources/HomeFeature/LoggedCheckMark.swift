import DesignSystem
import SwiftUI

/// The check mark beside the words that say an entry was logged: drawn on as it appears, or there at
/// once when the person has asked to reduce motion. It only decorates: the words say the same.
struct LoggedCheckMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.sectionHeading)
            .foregroundStyle(Color.front)
            .transition(reduceMotion ? .identity : AnyTransition(.symbolEffect(.drawOn)))
            .accessibilityHidden(true)
    }
}
