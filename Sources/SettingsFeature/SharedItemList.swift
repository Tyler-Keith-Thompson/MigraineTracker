import DesignSystem
import SharingRecord
import SwiftUI

/// The items of the record, newest first under a heading for each day, each a row that pushes its
/// detail, with chips that narrow them to one kind once two kinds or more were sent, then the export
/// and the deletion.
struct SharedItemList: View {
    @Bindable var record: SharingRecordModel
    /// The locale the days and times are written in, its calendar telling the days apart.
    let locale: Locale
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @ScaledSpacing(.betweenGroups) private var groupSpacing
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        VStack(alignment: .leading, spacing: groupSpacing) {
            SectionHeading("Sent in the last 30 days")
            // At the top of the list, as the button that deleted it goes with the items.
            if record.lastChange == .recordDeleted {
                SavedNote(SharingRecordWords.deleted)
                    .accessibilityIdentifier("sharedRecordDeleted")
            }
            switch record.load {
            case .checking:
                InlineNote(SharingRecordWords.checking)
                    .accessibilityIdentifier("sharedRecordList")
            case .failed:
                InlineNote(SharingRecordWords.cannotRead)
                    .leadingReadableWidth()
                    .accessibilityIdentifier("sharedRecordList")
            case .read(let items) where items.isEmpty:
                InlineNote(SharingRecordWords.empty)
                    .leadingReadableWidth()
                    .accessibilityIdentifier("sharedRecordList")
            case .read(let items):
                filterChips(items)
                days(items.filter(record.filter.includes))
                SharingRecordActions(record: record, items: items)
            }
        }
    }

    // None while the items are all of one kind, where a chip would narrow nothing.
    @ViewBuilder private func filterChips(_ items: [SharedItem]) -> some View {
        let choices = SharingRecordFilter.choices(among: items)
        if !choices.isEmpty {
            ChipRow {
                ForEach(choices, id: \.self) { filter in
                    Button(filter.title) { record.filter = filter }
                        .buttonStyle(.chip(isSelected: record.filter == filter))
                        .accessibilityAddTraits(record.filter == filter ? .isSelected : [])
                        .accessibilityIdentifier(filter.identifier)
                }
            }
        }
    }

    @ViewBuilder private func days(_ items: [SharedItem]) -> some View {
        if items.isEmpty {
            InlineNote(SharingRecordWords.emptyFilter)
                .leadingReadableWidth()
                .accessibilityIdentifier("sharedRecordList")
        } else {
            VStack(alignment: .leading, spacing: groupSpacing) {
                ForEach(SharedDay.days(of: items, in: zonedCalendar), id: \.start) { day in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(day.start.formatted(dayStyle))
                            .font(.bodyEmphasized)
                            .foregroundStyle(Color.ink)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(day.items) { item in
                            SharedItemRow(item: item, time: item.sentAt.formatted(timeStyle)) {
                                record.opened = item
                            }
                            Hairline()
                        }
                    }
                }
            }
            .accessibilityIdentifier("sharedRecordList")
        }
    }

    /// The calendar days are read in, in the screen's time zone.
    private var zonedCalendar: Calendar {
        var zoned = locale.calendar
        zoned.timeZone = timeZone
        return zoned
    }

    private var dayStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: zonedCalendar, timeZone: timeZone).weekday(.wide).month(.abbreviated).day()
    }

    private var timeStyle: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: zonedCalendar, timeZone: timeZone)
    }
}

/// The items sent on one calendar day.
struct SharedDay {
    /// The day's start.
    let start: Date
    /// Its items, newest first.
    let items: [SharedItem]

    /// The days of `items`, newest first, each holding its items in the order given.
    static func days(of items: [SharedItem], in calendar: Calendar) -> [SharedDay] {
        Dictionary(grouping: items) { calendar.startOfDay(for: $0.sentAt) }
            .map { SharedDay(start: $0.key, items: $0.value) }
            .sorted { $0.start > $1.start }
    }
}

/// One item of the list: what it is in plain words, where it went and when, and a chevron.
struct SharedItemRow: View {
    let item: SharedItem
    let time: String
    let action: () -> Void
    @ScaledSpacing(.betweenItems) private var spacing
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 44

    var body: some View {
        Button(action: action) {
            HStack(spacing: spacing) {
                VStack(alignment: .leading, spacing: lineSpacing) {
                    Text(item.plainName)
                        .font(.bodyRegular)
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(time) · to \(item.destination.name)")
                        .font(.footnoteRegular)
                        .foregroundStyle(Color.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.bodyEmphasized)
                    .foregroundStyle(Color.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: minimumHeight)
            .padding(.vertical, .betweenItems)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.plainName), \(time), to \(item.destination.name)")
        .accessibilityHint(item.kind.isRecordedAsSent ? "Shows exactly what was sent." : "Shows the values that were sent.")
        .accessibilityIdentifier("sharedItem-\(item.id.uuidString)")
    }
}
