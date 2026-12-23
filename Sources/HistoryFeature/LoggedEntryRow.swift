import DesignSystem
import SwiftUI

// Quiet rows rather than a box each: a long log of outlined boxes reads as a wall of frames, and the
// rows are one list, parted by a hairline. The row whose toggles are open is a unit the person is
// working in, so it alone is a card.
/// One row of the history's list: what it holds, stacked, over a hairline; or, while it holds the
/// toggles for what came before its entry, in a card.
struct LoggedEntryRow<Content: View>: View {
    /// Whether the row holds the toggles for what came before its entry.
    let isOpen: Bool
    @ViewBuilder let content: Content
    @ScaledSpacing(.betweenItems) private var spacing

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: spacing) {
            content
        }
        if isOpen {
            Card {
                stack
            }
        } else {
            stack
                .padding(.bottom, .betweenItems)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) {
                    Hairline()
                }
        }
    }
}
