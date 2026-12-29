import Foundation

/// The times a history line chart spans, and how it writes them, in the screen's locale, calendar
/// and time zone.
package struct TimelineSpan: Equatable {
    // The period's own start, so the charts of every line and period line up with the time they
    // name; for the whole history, which has no start of its own, the earliest point or entry, of
    // any kind whatever the filter shows, so picking a kind doesn't move the axis. A point stands at
    // its bucket's start, which can come before the period's.
    /// The times the chart spans, up to the end of the period.
    package let domain: ClosedRange<Date>
    /// How the chart writes a time, by how long it spans.
    package let timeStyle: Date.FormatStyle

    /// The span of a line whose first point stands at `firstPoint`, over `period` as read over
    /// `interval`, in which the earliest entry logged started at `firstEntry`.
    package init(
        firstPoint: Date?, period: HistoryPeriod, interval: DateInterval, firstEntry: Date?, locale: Locale, calendar: Calendar,
        timeZone: TimeZone
    ) {
        let first = firstPoint ?? (period == .all ? firstEntry : nil) ?? interval.start
        let others = period == .all ? [firstEntry].compactMap(\.self) : [interval.start]
        let start = (others + [first]).min() ?? first
        domain = min(start, interval.end) ... interval.end
        // Hours across a day or two, days across a few months, and months beyond.
        let length = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
        if length <= 2 * 86_400 {
            timeStyle = style.hour()
        } else if length <= 120 * 86_400 {
            timeStyle = style.month(.abbreviated).day()
        } else {
            timeStyle = style.month(.abbreviated).year()
        }
    }
}
