import DesignSystem
import SwiftUI

// History's histograms' disclosure in the insights' words: the system's group, whose chevron says
// open or closed by its turn as well as its color and which VoiceOver reads with its state, its label
// a section heading so the screen still scans by heading. Its content is made only while open, so a
// closed group holds nothing to read or find.
/// A section under a heading that opens and closes it, closed until opened, its content one under
/// another.
struct SectionDisclosure<Content: View>: View {
    /// The heading, with how many the section holds: "What you noted (3)".
    let title: String
    /// Whether the section is open.
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content
    @ScaledSpacing(.betweenItems) private var spacing

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            if isOpen {
                VStack(alignment: .leading, spacing: spacing) {
                    content
                }
                .padding(.top, .betweenItems)
            }
        } label: {
            Text(title)
                .font(.sectionHeading)
                .multilineTextAlignment(.leading)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
    }
}
