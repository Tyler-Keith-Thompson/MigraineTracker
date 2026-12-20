import DesignSystem
import SwiftUI

/// The studies every figure in the onboarding comes from: each full reference with a link that opens
/// the study, and a button back.
public struct SourcesView: View {
    private let onBack: () -> Void
    // The gaps grow with the text; the side margin stays fixed, as on the onboarding's pages.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    @ScaledMetric(relativeTo: .title2) private var citationSpacing: CGFloat = 8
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
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Text(OnboardingCopy.sourcesTitle)
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Text(OnboardingCopy.sourcesIntroduction)
                    .font(.title2Regular)
                    .foregroundStyle(Color.textPrimary)

                ForEach(Citation.all) { citation in
                    VStack(alignment: .leading, spacing: citationSpacing) {
                        Text(citation.reference)
                            .font(.title2Regular)
                            .foregroundStyle(Color.textPrimary)
                        Link(destination: citation.link) {
                            Text(OnboardingCopy.open(citation))
                                .font(.title2Bold)
                                .underline()
                                .foregroundStyle(Color.actionSecondary)
                                // A link centres text that wraps; the list reads down its leading edge.
                                .multilineTextAlignment(.leading)
                        }
                        .accessibilityLabel(OnboardingCopy.open(citation))
                    }
                }

                FullWidthButton(title: OnboardingCopy.back, hint: OnboardingCopy.backHint, prominence: .primary, action: onBack)
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // On an iPad, held to the width a line reads well at.
            .readableContentWidth()
            .padding(margin)
            // The header above names the screen where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle(OnboardingCopy.sourcesTitle)
        }
        .onReceive(inspection.notice) { inspection.visit(self, $0) }
    }
}
