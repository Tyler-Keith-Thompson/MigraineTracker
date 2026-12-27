import Announcements
import DesignSystem
import SharingRecord
import SwiftUI
import UsageAnalytics

/// The "Help improve Headfront" page: the switch for usage analytics and remote logging, then a row
/// that pushes the record of what Headfront shared, with how many items went in the last 30 days.
struct AnalyticsPage: View {
    /// The page's title.
    let title: String
    /// Whether usage analytics is on, the settings' own.
    @Binding var granted: Bool
    /// The analytics the switch turns on and off.
    let analytics: AnalyticsClient
    /// Where the record of what was shared stands, the settings' own.
    @Bindable var record: SharingRecordModel
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    // Given by SettingsView, as the Notifications page's is: ViewInspector builds a pushed page
    // outside SwiftUI, where an @Environment locale can read neither the host's nor the system's.
    /// The locale the record's days and times are written in.
    let locale: Locale
    // The settings' own: SwiftUI builds this page from their `body`, outside any container.
    /// Has VoiceOver say that a new anonymous ID was started.
    let announcements: AnnouncementService

    var body: some View {
        SettingsPageLayout(title: title) {
            AnalyticsSection(granted: $granted, analytics: analytics, deviceName: deviceName)
            SettingsRow(
                title: SharingRecordPage.title,
                hint: "Shows the usage events, log lines, feature flag checks and performance data Headfront sent.",
                identifier: "sharedRecordRow",
                value: record.load.countWords
            ) {
                record.showsRecord = true
            }
        }
        // Read each time the page shows, as what was sent since adds to it.
        .task { await record.read(analytics: analytics) }
        // A flag rather than an item, as SettingsView's own pages, so ViewInspector follows it.
        .navigationDestination(isPresented: $record.showsRecord) {
            SharingRecordPage(
                granted: $granted, analytics: analytics, record: record,
                deviceName: deviceName, locale: locale, announcements: announcements
            )
        }
    }
}

extension SharingRecordLoad {
    /// What the row says of the record: how many items went in the last 30 days.
    var countWords: String {
        switch self {
        case .checking: "Checking…"
        case .failed: "Can't be read now"
        case .read(let items) where items.isEmpty: "Nothing in the last 30 days"
        case .read(let items): items.count == 1 ? "1 sent in the last 30 days" : "\(items.count) sent in the last 30 days"
        }
    }
}
