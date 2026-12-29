import DesignSystem
import SwiftUI

// The words of each action alone, on one line, so a long log doesn't end every entry in a box; one
// over the other at the accessibility sizes, where beside each other they would squeeze the words
// into narrow columns. Actions as wide as their words can't wrap beside each other, so on an iPhone 320
// points wide they are one over the other from the sizes where they don't fit: in a row they widened the
// whole log past both edges of the screen.
/// A row of the history's list's actions: the one for what came before its entry, then Delete,
/// beside each other, or one over the other at the accessibility sizes; or the two that change its entry.
struct LoggedEntryActions<Content: View>: View {
    /// Whether the actions are as wide as their words, and so stand one over the other where they don't
    /// fit on a line.
    var areAsWideAsTheirWords = false
    @ViewBuilder let content: Content
    @ScaledSpacing(.betweenGroups) private var spacing
    // So two actions whose words wrap don't read as one.
    @ScaledSpacing(.betweenItems) private var stackedSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: stackedSpacing))
            : areAsWideAsTheirWords
            ? AnyLayout(RowOrColumnLayout(spacing: spacing, columnSpacing: 0, spreads: false))
            : AnyLayout(HStackLayout(alignment: .center, spacing: spacing))
        layout {
            content
        }
    }
}
