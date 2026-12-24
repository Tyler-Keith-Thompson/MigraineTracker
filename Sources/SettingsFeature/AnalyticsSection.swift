import DesignSystem
import SwiftUI
import UsageAnalytics

/// The "Help improve Headfront" page's switch for usage analytics and remote logging: what is
/// noted and what never is, a large row that turns it on and off, and what that means now in plain
/// words.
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
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            // What it lists must match UsageAnalytics' events and what RemoteLogging sends.
            Text("""
                Notes how you use Headfront: which screens you open, whether you finished the \
                introduction, the units you pick, and whether you turn on sync or let Headfront use your \
                calendar, Health data or medications. It also notes what went wrong and, at times, more of \
                what Headfront does, such as how long its work takes. Never your migraines or other pain, \
                what came before them, the air pressure, your location, your Health data or your risk.
                """)
                .font(.bodyRegular)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
            SwitchRow(title: "Share how you use Headfront", isOn: granted, identifier: "analyticsSwitch") {
                granted.toggle()
                analytics.setGranted(granted)
            }
            InlineNote(granted ? Self.onWords(deviceName: deviceName) : Self.offWords)
                .leadingReadableWidth()
                .accessibilityIdentifier("analyticsStatus")
        }
    }

    private static let offWords = "Off. Nothing is noted."
    private static func onWords(deviceName: String) -> String {
        """
        On. The notes go from this \(deviceName) to PostHog, Sentry and Axiom, the services Headfront uses \
        to see how it's used and what went wrong, with nothing that identifies you. They're never sold.
        """
    }
}
