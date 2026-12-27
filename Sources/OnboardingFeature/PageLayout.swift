import DesignSystem
import SwiftUI

/// The shape every onboarding page shares: one column from the leading edge of a symbol, a title,
/// plain paragraphs, the page's own content (its choices) and, once the person has answered, what
/// they chose, scrolling when the text is
/// too large to fit; under it, pinned, the page's actions, then its quieter ones. In a regular width
/// the paragraphs keep to the readable width at the leading edge and the actions to it, centered.
///
/// Up to the largest standard text size the actions stay on screen without scrolling. At the
/// accessibility sizes they all go to the end of what scrolls: two pinned buttons there took more
/// than half the screen and left the words a sliver to scroll in.
struct PageLayout<Content: View, Actions: View, More: View>: View {
    let symbol: String
    let title: String
    let paragraphs: [String]
    /// What the person chose, said once they have answered, or nil.
    var answer: String?
    /// What went wrong with the person's answer, said in its place, or nil.
    var failure: String?
    /// What the page holds under its paragraphs, such as choices, scrolling with them.
    let content: Content
    /// The page's actions, full width: its primary one, and the one beside it.
    let actions: Actions
    /// The page's quieter actions, in the words alone: Sources, Skip.
    let more: More
    // The gaps grow with the text; the side margin stays fixed (Spacing.margin), since a margin that
    // grew would squeeze the largest text sizes into a narrow column.
    @ScaledSpacing(.betweenGroups) private var spacing
    @ScaledSpacing(.betweenItems) private var buttonSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A page with `content` under its paragraphs.
    init(
        symbol: String,
        title: String,
        paragraphs: [String],
        answer: String? = nil,
        failure: String? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder more: () -> More
    ) {
        self.symbol = symbol
        self.title = title
        self.paragraphs = paragraphs
        self.answer = answer
        self.failure = failure
        self.content = content()
        self.actions = actions()
        self.more = more()
    }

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

                content

                if let answer {
                    Text(answer)
                        .font(.bodyRegular)
                        .bold()
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .leadingReadableWidth()
                }

                if let failure {
                    Text(failure)
                        .font(.bodyRegular)
                        .foregroundStyle(Color.signal)
                        .fixedSize(horizontal: false, vertical: true)
                        .leadingReadableWidth()
                        .accessibilityIdentifier("pageFailure")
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
        // screen at every text size without scrolling. In a regular width the actions keep to the
        // readable width, centered, as Home's do (pinnedActionWidth()), while the bar's surface
        // spans the screen's foot.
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
        .pinnedActionWidth()
    }
}

extension PageLayout where Content == EmptyView {
    /// A page of words alone, with no content under its paragraphs.
    init(
        symbol: String,
        title: String,
        paragraphs: [String],
        answer: String? = nil,
        failure: String? = nil,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder more: () -> More
    ) {
        self.init(
            symbol: symbol,
            title: title,
            paragraphs: paragraphs,
            answer: answer,
            failure: failure,
            content: { EmptyView() },
            actions: actions,
            more: more
        )
    }
}
