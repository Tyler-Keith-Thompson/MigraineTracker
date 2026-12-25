import DesignSystem
import SwiftUI

/// The buttons pinned to the bottom of the home screen: the one that logs the main kind of pain, and
/// under it the text button that logs another, which goes to the end of what scrolls instead at the
/// accessibility text sizes.
///
/// They span the width between the margins, or in a regular width the readable width, centered, the
/// text button centered under its capsule. In a compact height (an iPhone held sideways) two rows of
/// buttons would take a third of the screen, so the text button goes beside the capsule, on the
/// trailing side, as wide as its words.
struct PinnedActions<Main: View, Other: View>: View {
    /// The button that logs the main kind.
    let mainButton: Main
    /// The button that logs another kind.
    let otherKindButton: Other
    // The gap between the buttons grows with the text; the side margin stays fixed (Spacing.margin).
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenGroups) private var gutter
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    // Spelled out, as the private spacing would make the memberwise one private.
    init(mainButton: Main, otherKindButton: Other) {
        self.mainButton = mainButton
        self.otherKindButton = otherKindButton
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            mainButton.pinnedActionWidth()
        } else if verticalSizeClass == .compact {
            HStack(spacing: gutter) {
                mainButton.pinnedActionWidth()
                otherKindButton.fixedSize()
            }
        } else {
            VStack(spacing: lineSpacing) {
                mainButton
                otherKindButton
            }
            .pinnedActionWidth()
        }
    }
}
