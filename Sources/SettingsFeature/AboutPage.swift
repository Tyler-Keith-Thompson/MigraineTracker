import DesignSystem
import SwiftUI

/// The "About and sources" page: a button that shows the onboarding again, one that lists the
/// studies it cites, and the credit for the weather and air quality data, with a link to each source
/// and to their licence.
struct AboutPage: View {
    /// Shows the onboarding in the settings' place.
    let showOnboarding: () -> Void
    /// Shows the studies in the settings' place.
    let showSources: () -> Void
    @ScaledSpacing(.betweenSections) private var groupSpacing
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        SettingsPageLayout(title: SettingsPage.about.title) {
            VStack(alignment: .leading, spacing: groupSpacing) {
                VStack(alignment: .leading, spacing: rowSpacing) {
                    aboutButton("How Headfront works", hint: "Shows the introduction again.", action: showOnboarding)
                    aboutButton("Sources", hint: "Lists the studies Headfront's figures come from.", action: showSources)
                }
                // Last, as a credit is: the weather's and the air's licence asks that it be shown.
                DataSourcesSection()
            }
        }
    }

    // As wide as its words: a full-width capsule is kept for a screen's one main action.
    private func aboutButton(_ title: String, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(.compact)
        .tint(Color.front)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }
}
