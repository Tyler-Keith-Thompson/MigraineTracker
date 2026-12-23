import DesignSystem
import SwiftUI

/// The studies every figure in the onboarding comes from: each full reference with a link that opens
/// the study, and a button back.
public struct SourcesView: View {
    private let onBack: () -> Void
    // The gaps grow with the text; the side margin stays fixed (Spacing.margin), as on the
    // onboarding's pages.
    @ScaledSpacing(.betweenGroups) private var spacing
    @ScaledSpacing(.withinItem) private var citationSpacing
    @ScaledSpacing(.betweenItems) private var buttonSpacing
    @ScaledMetric(relativeTo: .body) private var linkHeight: CGFloat = 44
    // ViewInspector reads the view after it updates through this (its guide's "approach 2"): the one
    // hook production code carries for tests, since a SwiftUI view can't be inspected otherwise.
    let inspection = Inspection<Self>()

    /// The screen.
    ///
    /// - Parameter onBack: Called, on the main actor, when the person taps Back.
    public init(onBack: @escaping () -> Void) {
        self.onBack = onBack
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                Text(OnboardingCopy.sourcesTitle)
                    .font(.screenTitle)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                Text(OnboardingCopy.sourcesIntroduction)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .leadingReadableWidth()

                // A list parted by hairlines, as the history's log is: a box for each study would
                // read as a wall of frames.
                ForEach(Citation.all) { citation in
                    VStack(alignment: .leading, spacing: citationSpacing) {
                        Text(citation.reference)
                            .font(.bodyRegular)
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .leadingReadableWidth()
                        Link(destination: citation.link) {
                            Text(OnboardingCopy.open(citation))
                                .font(.bodyRegular.weight(.semibold))
                                .underline()
                                .foregroundStyle(Color.front)
                                // A link centres text that wraps; the list reads down its leading edge.
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minHeight: linkHeight, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(OnboardingCopy.open(citation))
                    }
                    .padding(.bottom, citationSpacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) {
                        Hairline()
                    }
                }
            }
            // The list's rows and their hairlines span the width between the margins; the sentences in
            // them keep to the readable width.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.margin)
            // The header above names the screen where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle(OnboardingCopy.sourcesTitle)
        }
        // Pinned, as the onboarding's own actions are, so the way back is on screen without scrolling.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PageButton(title: OnboardingCopy.back, hint: OnboardingCopy.backHint, style: .primary, action: onBack)
                .pinnedActionWidth()
                .padding(.horizontal, Spacing.margin)
                .padding(.vertical, buttonSpacing)
                .background(Color.surface)
        }
        .background(Color.surface)
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }
}
