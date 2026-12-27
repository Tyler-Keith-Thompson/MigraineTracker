import DesignSystem
import SwiftUI

// The words of each action alone, on one line, so a long log doesn't end every entry in a box; one
// over the other at the accessibility sizes, where beside each other they would squeeze the words
// into narrow columns.
/// A row of the history's list's actions: the one for what came before its entry, then Delete,
/// beside each other, or one over the other at the accessibility sizes.
struct LoggedEntryActions<Content: View>: View {
    @ViewBuilder let content: Content
    @ScaledSpacing(.betweenGroups) private var spacing
    // So two actions whose words wrap don't read as one.
    @ScaledSpacing(.betweenItems) private var stackedSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: stackedSpacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: spacing))
        layout {
            content
        }
    }
}
