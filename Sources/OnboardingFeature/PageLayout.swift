import DesignSystem
import SwiftUI

/// The shape every onboarding page shares: one column from the leading edge of a symbol, a title,
/// plain paragraphs and, once the person has answered, what they chose, scrolling when the text is
/// too large to fit; under it, pinned, the page's actions, then its quieter ones. In a regular width
/// the paragraphs keep to the readable width and the actions span the width between the margins.
///
/// Up to the largest standard text size the actions stay on screen without scrolling. At the
/// accessibility sizes they all go to the end of what scrolls: two pinned buttons there took more
/// than half the screen and left the words a sliver to scroll in.
struct PageLayout<Actions: View, More: View>: View {
    let symbol: String
    let title: String
    let paragraphs: [String]
    /// What the person chose, said once they have answered, or nil.
    var answer: String?
    /// The page's actions, full width: its primary one, and the one beside it.
    @ViewBuilder let actions: Actions
    /// The page's quieter actions, in the words alone: Sources, Skip.
    @ViewBuilder let more: More
    // The gaps grow with the text; the side margin stays fixed (Spacing.margin), since a margin that
    // grew would squeeze the largest text sizes into a narrow column.
    @ScaledSpacing(.betweenGroups) private var spacing
    @ScaledSpacing(.betweenItems) private var buttonSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                Image(systemName: symbol)
                    .font(.screenTitle)
                    .imageScale(.large)
                    .foregroundStyle(Color.front)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.screenTitle)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                // The sentences alone keep to the width a line reads well at, from the title's edge.
                ForEach(paragraphs, id: \.self) { paragraph in
                    Text(paragraph)
                        .font(.bodyRegular)
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .leadingReadableWidth()
                }

                if let answer {
                    Text(answer)
                        .font(.bodyRegular)
                        .bold()
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .leadingReadableWidth()
                }

                if dynamicTypeSize.isAccessibilitySize {
                    allActions
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.margin)
            // The header above names the page where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle(title)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Pinned below what scrolls rather than in it, as Home's button is, so the way on is on
        // screen at every text size without scrolling. As wide as the space between the margins in
        // a regular width too, as Home's pinned button is: the bar spans the screen's foot, and a
        // capsule stopping at the sentences' width left the bar's trailing third empty.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !dynamicTypeSize.isAccessibilitySize {
                allActions
                    .padding(.horizontal, Spacing.margin)
                    .padding(.vertical, buttonSpacing)
                    .background(Color.surface)
            }
        }
        .background(Color.surface)
    }

    /// The page's actions, then its quieter ones under them.
    private var allActions: some View {
        VStack(spacing: buttonSpacing) {
            actions
            VStack(spacing: 0) {
                more
            }
        }
    }
}
