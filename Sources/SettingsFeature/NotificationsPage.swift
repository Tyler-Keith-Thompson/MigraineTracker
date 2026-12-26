import DesignSystem
import MigraineLog
import MigrainePrediction
import MigraineRiskService
import SwiftUI

/// The Notifications page: what a high risk does, a question or a warning ahead, with how right the
/// day-ahead predictions have been; the switch for a notification when the forecast looks like the
/// person's days; and the hours no question goes out in.
struct NotificationsPage: View {
    /// Where the forecast notification's switch stands, the settings' own.
    @Binding var matchStep: MatchNotificationStep
    // The settings' own, resolved in their container: SwiftUI builds this page from their `body`,
    // outside any container.
    /// The preference the forecast notification's switch turns on and off.
    let matchPreference: MatchNotificationPreference
    /// Where the read of each kind's day-ahead precision stands.
    let precision: DayAheadPrecisionStep
    /// The quiet hours picked.
    let quietHours: QuietHours
    /// Whether the quiet hours are the pick made last, which their section says is in use.
    let quietHoursJustPicked: Bool
    /// The kind of pain the person logs most, which the words name.
    let mainKind: PainKind
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    /// The locale whose clock the hours are written in.
    let locale: Locale
    /// Keeps the quiet hours the person picked.
    let pickQuietHours: @MainActor (QuietHours) -> Void
    @ScaledSpacing(.betweenSections) private var sectionSpacing

    var body: some View {
        SettingsPageLayout(title: SettingsPage.notifications.title) {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                NotificationStatusSection(step: precision, mainKind: mainKind)
                MatchNotificationSection(step: $matchStep, preference: matchPreference, mainKind: mainKind, deviceName: deviceName)
                QuietHoursSection(quietHours: quietHours, isJustPicked: quietHoursJustPicked, locale: locale, pick: pickQuietHours)
            }
        }
    }
}
