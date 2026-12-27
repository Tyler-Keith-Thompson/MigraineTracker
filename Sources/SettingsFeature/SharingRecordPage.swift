import Announcements
import DesignSystem
import SharingRecord
import SwiftUI
import UsageAnalytics

/// What Headfront has shared: what is and never is sent, the switch, the anonymous ID events go
/// under, then every item sent in the last 30 days, newest first and grouped by day, each pushing
/// its detail; under them the record's export as JSON and its deletion, after asking.
///
/// A record deleted or a new ID started is said where the person did it (``SharingRecordChange``), and
/// by VoiceOver, until their next action here or until they leave.
///
/// While sharing is off the page says nothing new is sent, and still lists what went before.
struct SharingRecordPage: View {
    /// The page's title, which the analytics page's row says too.
    static let title = "What Headfront has shared"

    /// Whether usage analytics is on, the settings' own.
    @Binding var granted: Bool
    /// The analytics the switch turns on and off.
    let analytics: AnalyticsClient
    /// Where the record stands, the settings' own.
    @Bindable var record: SharingRecordModel
    /// What the words call this device, "iPhone" or "iPad".
    let deviceName: String
    /// The locale the days and times are written in.
    let locale: Locale
    /// Has VoiceOver say that a new anonymous ID was started.
    let announcements: AnnouncementService
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @ScaledSpacing(.betweenSections) private var sectionSpacing

    var body: some View {
        SettingsPageLayout(title: Self.title) {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                VStack(alignment: .leading, spacing: rowSpacing) {
                    Text(SharingRecordWords.summary(deviceName: deviceName))
                        .font(.bodyRegular)
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .leadingReadableWidth()
                    SwitchRow(title: "Share how you use Headfront", isOn: granted, identifier: "sharedRecordSwitch") {
                        granted.toggle()
                        record.setGranted(granted, analytics: analytics)
                    }
                    InlineNote(granted ? SharingRecordWords.on(deviceName: deviceName) : SharingRecordWords.off)
                        .leadingReadableWidth()
                        .accessibilityIdentifier("sharedRecordStatus")
                }
                AnonymousIDSection(record: record, analytics: analytics, announcements: announcements)
                SharedItemList(record: record, locale: locale)
            }
        }
        .task { await record.read(analytics: analytics) }
        .navigationDestination(isPresented: showsItem) {
            if let item = record.opened {
                SharedItemPage(item: item, locale: locale, showsRawJSON: $record.showsRawJSON)
            }
        }
    }

    /// Whether an item's detail shows; going back lets go of it and closes its raw JSON.
    private var showsItem: Binding<Bool> {
        Binding(
            get: { record.opened != nil },
            set: { shows in
                if !shows {
                    record.opened = nil
                    record.showsRawJSON = false
                }
            }
        )
    }
}

/// The anonymous ID events go under now, and a button that starts a new one.
struct AnonymousIDSection: View {
    @Bindable var record: SharingRecordModel
    let analytics: AnalyticsClient
    let announcements: AnnouncementService
    @ScaledSpacing(.betweenItems) private var rowSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            SectionHeading("Your anonymous ID")
            if let anonymousID = record.anonymousID {
                // Lowercased, as PostHog's events carry it.
                Text(anonymousID.uuidString.lowercased())
                    .font(.footnoteRegular.monospaced())
                    .foregroundStyle(Color.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sharedAnonymousID")
                InlineNote(SharingRecordWords.anonymousID)
                    .leadingReadableWidth()
                Button("Start a new anonymous ID") {
                    record.startNewAnonymousID(analytics: analytics)
                    announcements.announce(SharingRecordWords.newAnonymousID)
                }
                .buttonStyle(.compact)
                .accessibilityIdentifier("sharedNewAnonymousID")
                if record.lastChange == .newAnonymousID {
                    SavedNote(SharingRecordWords.newAnonymousID)
                        .accessibilityIdentifier("sharedNewAnonymousIDStarted")
                }
            } else {
                InlineNote(SharingRecordWords.noAnonymousID)
                    .leadingReadableWidth()
                    .accessibilityIdentifier("sharedAnonymousID")
            }
        }
    }
}
