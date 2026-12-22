import DesignSystem
import SwiftUI
import UsageAnalytics

/// The settings screen's switch for usage analytics: a heading, what is noted and what never is, a
/// large row that turns it on and off, and what that means now in plain words.
///
/// It is off until the person turns it on, here or at the end of the onboarding. Turning it off
/// drops what was noted and not yet sent, and notes nothing after.
struct AnalyticsSection: View {
    /// Whether usage analytics is on, the settings' own.
    @Binding var granted: Bool
    // The settings' own, resolved in their container: SwiftUI builds this section from their
    // `body`, outside any container.
    /// The analytics the switch turns on and off.
    let analytics: AnalyticsClient
    // Given by SettingsView rather than read from the environment here: ViewInspector builds a child
    // view outside SwiftUI, where an @Environment property holds the host's value only when the
    // library's byte-pattern injection finds exactly one match in the struct's bytes; when it
    // doesn't, the property reads the simulator's.
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            Text("Help improve Headfront")
                .font(.titleBold)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            // What it lists must match UsageAnalytics' events.
            Text("""
                Notes how you use Headfront: which screens you open, whether you finished the \
                introduction, the units you pick, and whether you turn on sync. Never your migraines \
                or other pain, what came before them, the air pressure, your location, your Health \
                data or your risk.
                """)
                .font(.bodyRegular)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            SwitchRow(title: "Share how you use Headfront", isOn: granted, identifier: "analyticsSwitch") {
                granted.toggle()
                analytics.setGranted(granted)
            }
            Text(granted ? Self.onWords(deviceName: deviceName) : Self.offWords)
                .font(.title2Regular)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("analyticsStatus")
        }
    }

    private static let offWords = "Off. Nothing is noted."
    private static func onWords(deviceName: String) -> String {
        "On. For now the notes stay on this \(deviceName). They're never sold or shared."
    }
}
