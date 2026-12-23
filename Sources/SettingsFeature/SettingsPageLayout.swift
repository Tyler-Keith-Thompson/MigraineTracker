import DesignSystem
import SwiftUI

// History's pushed log is the model: the title in the content, in the screen's own type, rather
// than the navigation bar's, which shows the back button alone.
/// A page the settings list pushes: its title, a header in the screen title's type, over what the
/// page holds, in one column from the leading edge on the surface, as wide as the space between the
/// margins; each section holds its own sentences to the readable width.
struct SettingsPageLayout<Content: View>: View {
    /// The page's title.
    let title: String
    /// What the page holds under its title.
    @ViewBuilder let content: Content
    @ScaledSpacing(.betweenGroups) private var spacing

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                Text(title)
                    .font(.screenTitle)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.margin)
        }
        .background(Color.surface)
        .toolbar(.visible, for: .navigationBar)
    }
}
