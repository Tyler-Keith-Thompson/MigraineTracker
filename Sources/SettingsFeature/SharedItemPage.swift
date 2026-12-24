import DesignSystem
import SharingRecord
import SwiftUI

/// One item of the record: what it is in plain words, where it went and when, each member sent with
/// its exact value and what it means, then the raw JSON behind "Show exactly what was sent"; for
/// performance data, which goes as protobuf, a note that it shows the values sent, and that JSON
/// behind "Show the values sent as JSON".
struct SharedItemPage: View {
    let item: SharedItem
    /// The locale the time it was sent is written in.
    let locale: Locale
    /// Whether the raw JSON shows, the settings' own.
    @Binding var showsRawJSON: Bool
    @ScaledSpacing(.withinItem) private var lineSpacing
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        SettingsPageLayout(title: item.plainName) {
            InlineNote("Sent to \(item.destination.name) \(item.sentAt.formatted(sentStyle))")
                .leadingReadableWidth()
                .accessibilityIdentifier("sharedItemSent")
            if !item.kind.isRecordedAsSent {
                InlineNote(SharingRecordWords.notAsSent)
                    .leadingReadableWidth()
                    .accessibilityIdentifier("sharedItemNotAsSent")
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(item.fields) { field in
                    VStack(alignment: .leading, spacing: lineSpacing) {
                        Text(field.name)
                            .font(.bodyEmphasized)
                            .foregroundStyle(Color.ink)
                        Text(field.value)
                            .font(.footnoteRegular.monospaced())
                            .foregroundStyle(Color.ink)
                            .textSelection(.enabled)
                        Text(field.meaning)
                            .font(.footnoteRegular)
                            .foregroundStyle(Color.inkMuted)
                            .leadingReadableWidth()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, .betweenItems)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sharedField-\(field.name)")
                    Hairline()
                }
            }
            Disclosure(isExpanded: $showsRawJSON, identifier: "sharedRawJSON") {
                Text(item.prettyJSON)
                    .font(.footnoteRegular.monospaced())
                    .foregroundStyle(Color.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, .withinItem)
                    .accessibilityIdentifier("sharedRawJSONText")
            } label: {
                Text(item.kind.isRecordedAsSent ? "Show exactly what was sent" : "Show the values sent as JSON")
                    .font(.bodyEmphasized)
                    .foregroundStyle(Color.front)
            }
        }
    }

    private var sentStyle: Date.FormatStyle {
        Date.FormatStyle(date: .abbreviated, time: .standard, locale: locale, calendar: locale.calendar, timeZone: timeZone)
    }
}
