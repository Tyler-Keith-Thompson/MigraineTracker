import DesignSystem
import SwiftUI

/// The shape every onboarding page shares: a symbol, a large title, plain paragraphs, then its
/// buttons, scrolling when the text is too large to fit.
struct PageLayout<Buttons: View>: View {
    let symbol: String
    let title: String
    let paragraphs: [String]
    @ViewBuilder let buttons: Buttons
    // The gaps grow with the text; the side margin stays fixed, since a margin that grew would
    // squeeze the largest text sizes into a narrow column.
    private let margin: CGFloat = 24
    @ScaledMetric(relativeTo: .largeTitle) private var sectionSpacing: CGFloat = 24
    @ScaledMetric(relativeTo: .title2) private var buttonSpacing: CGFloat = 16

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Image(systemName: symbol)
                    .font(.largeTitleBold)
                    .imageScale(.large)
                    .foregroundStyle(Color.actionPrimary)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.largeTitleBold)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                ForEach(paragraphs, id: \.self) { paragraph in
                    Text(paragraph)
                        .font(.title2Regular)
                        .foregroundStyle(Color.textPrimary)
                }

                VStack(spacing: buttonSpacing) {
                    buttons
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // On an iPad, held to the width a line reads well at.
            .readableContentWidth()
            .padding(margin)
            // The header above names the page where it stands alone; this names it wherever a
            // navigation container hosts it.
            .navigationTitle(title)
        }
    }
}
