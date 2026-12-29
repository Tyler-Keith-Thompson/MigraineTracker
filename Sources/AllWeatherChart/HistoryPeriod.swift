import Foundation

/// How far back the history screen's pressure charts reach: the past day, week or month, or the
/// whole history.
package enum HistoryPeriod: CaseIterable, Hashable {
    /// The past day, from this time yesterday.
    case day
    /// The past week, from this time seven days ago.
    case week
    /// The past month, from this date and time a month ago.
    case month
    /// Everything the history holds.
    case all

    /// The period's name, as its button writes it: "Day", "Week", "Month", "All".
    package var title: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .all: "All"
        }
    }

    /// The span the period covers, as words that follow a chart's name: "past week", "all time".
    package var span: String {
        switch self {
        case .day: "past day"
        case .week: "past week"
        case .month: "past month"
        case .all: "all time"
        }
    }

    // By the calendar rather than by a count of seconds, so a day across a change to or from
    // daylight saving time starts at the same time of day it ends at.
    /// The span of time the period covers, up to `now`.
    ///
    /// - Parameters:
    ///   - now: The end of the span.
    ///   - calendar: The calendar whose days, weeks and months count back from `now`.
    /// - Returns: The span from a day, a week or a month before `now`, or from the distant past for
    ///   ``all``, to `now`.
    package func interval(endingAt now: Date, in calendar: Calendar) -> DateInterval {
        // A calendar can't count back from a date beyond its range, whose span then reaches back as
        // far as the calendar goes; the distant past is no later than any date, so the span's end is
        // never before its start.
        let start = component.flatMap { calendar.date(byAdding: $0, value: -1, to: now) } ?? .distantPast
        return DateInterval(start: min(start, now), end: now)
    }

    // A day ahead for a day, as the forecast's hours read one by one at a day's width; three for a
    // week, the stretch a front takes to come through, still about a third of the chart, so the
    // week behind keeps most of the width. Month and All show none: at their widths a few days of
    // dashes would sit in a sliver at the edge, and their points are wider than the forecast's hours.
    /// How far past now the period's charts show the forecast: a day for ``day``, three for
    /// ``week``, and `nil`, none, for ``month`` and ``all``.
    package var forecastSpan: TimeInterval? {
        switch self {
        case .day: 24 * 60 * 60
        case .week: 3 * 24 * 60 * 60
        case .month, .all: nil
        }
    }

    /// The calendar component the period counts back one of, or `nil` for the whole history.
    private var component: Calendar.Component? {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .all: nil
        }
    }
}
