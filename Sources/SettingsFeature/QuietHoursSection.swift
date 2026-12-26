import DesignSystem
import MigrainePrediction
import SwiftUI

// Hours rather than a DatePicker's minutes: an hour is what a person means by "after 10", and a
// menu of 24 large rows is easier to hit than a wheel of minutes. A menu over a Picker rather than a
// menu-style Picker, so the target is a bordered box as large as a choice.
/// "Don't ask between", with the hour the quiet hours start and the hour they end, each picked from a
/// menu of the day's hours on the person's clock, over where they stand in words, and, once picked,
/// that they are in use.
struct QuietHoursSection: View {
    /// The quiet hours picked.
    let quietHours: QuietHours
    /// Whether they are the pick made last, which the section says is in use.
    let isJustPicked: Bool
    // Given by SettingsView, as the device name is: ViewInspector builds a child view outside
    // SwiftUI, where an environment value can read the simulator's.
    /// The locale whose clock, 12- or 24-hour, the hours are written in.
    let locale: Locale
    /// Keeps the quiet hours picked.
    let pick: @MainActor (QuietHours) -> Void
    @ScaledSpacing(.betweenItems) private var rowSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            SectionHeading("Don't ask between")
            rowLayout {
                HourMenu(title: "Don't ask from", minute: quietHours.start, locale: locale, identifier: "quietHoursStart") { hour in
                    pickHours(start: hour * 60, end: quietHours.end)
                }
                Text("and")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.ink)
                    .accessibilityHidden(true)
                HourMenu(title: "Until", minute: quietHours.end, locale: locale, identifier: "quietHoursEnd") { hour in
                    pickHours(start: quietHours.start, end: hour * 60)
                }
            }
            if isJustPicked {
                SavedNote(quietHours.inUseWords(locale: locale))
                    .accessibilityIdentifier("settingsPickInUse")
            }
            InlineNote(quietHours.words(locale: locale))
                .leadingReadableWidth()
                .accessibilityIdentifier("quietHoursStatus")
        }
    }

    // Side by side, or one over the other at the accessibility sizes, where two menus and the word
    // between them don't fit a line.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
            : AnyLayout(HStackLayout(spacing: rowSpacing))
    }

    /// Keeps the quiet hours from `start` up to `end`.
    private func pickHours(start: Int, end: Int) {
        // Never thrown: every minute here is a whole hour of the day, or one the preference held.
        guard let picked = try? QuietHours(start: start, end: end) else { return }
        pick(picked)
    }
}

/// A large box showing an hour that opens a menu of the day's hours.
private struct HourMenu: View {
    /// What VoiceOver calls the menu.
    let title: String
    /// The minute past midnight shown.
    let minute: Int
    let locale: Locale
    /// The identifier tests find the menu by.
    let identifier: String
    /// Picks the hour chosen, 0 to 23.
    let choose: @MainActor (Int) -> Void
    @ScaledSpacing(.betweenItems) private var padding
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 44

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        let words = QuietHours.clockWords(minute: minute, locale: locale)
        Menu {
            Picker(title, selection: Binding(get: { minute / 60 }, set: choose)) {
                ForEach(0 ..< 24, id: \.self) { hour in
                    Text(QuietHours.clockWords(minute: hour * 60, locale: locale)).tag(hour)
                }
            }
            .accessibilityLabel(title)
        } label: {
            Text(words)
                .font(.bodyEmphasized)
                .monospacedDigit()
                .foregroundStyle(Color.front)
                .padding(.horizontal, .betweenGroups)
                .padding(.vertical, .betweenItems)
                .frame(minHeight: minimumHeight)
                .background(shape.fill(Color.raised))
                .overlay(shape.strokeBorder(Color.front, lineWidth: 1))
                .contentShape(shape)
        }
        .accessibilityLabel(title)
        .accessibilityValue(words)
        .accessibilityIdentifier(identifier)
    }
}

extension QuietHours {
    // Formatted rather than written by hand, so the person's own 12- or 24-hour clock decides. The
    // hour alone on a 12-hour clock, "10 PM", where its AM or PM marks it as a time; with its minutes
    // on a 24-hour one, "22:00", where "22" alone wouldn't read as one. A day in GMT, so no change to
    // summer time moves the hour. Duplicates the risk service's notification hour words, which it
    // can't share without exporting a format.
    /// The clock time `minute` past midnight in `locale`: "10 PM", "10:30 PM" or "22:00".
    static func clockWords(minute: Int, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: .gmt)
        let time = Date(timeIntervalSince1970: TimeInterval(minute * 60))
        let twelveHour = locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven
        return twelveHour && minute.isMultiple(of: 60) ? time.formatted(style.hour()) : time.formatted(style.hour().minute())
    }

    /// Where the quiet hours stand, in words.
    fileprivate func words(locale: Locale) -> String {
        guard !isEmpty else { return "Notifications can come at any hour." }
        let start = Self.clockWords(minute: start, locale: locale)
        let end = Self.clockWords(minute: end, locale: locale)
        return "No question or warning goes out from \(start) until \(end). "
            + "If your risk was high meanwhile, Headfront asks about it after \(end)."
    }
}
