import Foundation

/// How busy each day of a span of the person's calendar is, worked out from when its events take
/// place and nothing else about them.
///
/// **Booked hours** are the union of the day's events with a time, each cut to the day: two events
/// that overlap book the hours they share once, and an event that runs past midnight books its
/// hours on each day it touches. **All-day events** are counted apart and book no hours, so a
/// birthday doesn't fill the day. An event counts on each day it overlaps; one that takes no time
/// counts on the day it starts in, booking nothing.
///
/// Each day the span touches has a load, a free one when no event falls on it; a day outside it has
/// none, as nothing was read for it.
///
/// ```swift
/// let load = CalendarLoad(events: events, covering: thisWeek, calendar: .current)
/// // load[CalendarDay(year: 2026, month: 12, day: 14)]?.bookedHours == 6.5
/// ```
public struct CalendarLoad: Hashable, Sendable {
    /// Each day's load, by day.
    public let days: [CalendarDay: CalendarDayLoad]

    /// The loads `days` gives, as given.
    ///
    /// - Parameter days: Each day's load, by day.
    public init(days: [CalendarDay: CalendarDayLoad]) {
        self.days = days
    }

    /// The load of each day `interval` touches in `calendar`, from `events`.
    ///
    /// - Parameters:
    ///   - events: Every event that takes place, at least in part, on the days `interval` touches, in
    ///     any order; others are left out.
    ///   - interval: The span read: each day from the one holding its start to the one holding the
    ///     moment before its end gets a load (the start's alone for an interval of no length).
    ///   - calendar: The calendar and time zone the days are counted in.
    /// - Complexity: O(*n* *d* + *n* log *n*) for *n* events and *d* days.
    public init(events: some Sequence<CalendarEvent>, covering interval: DateInterval, calendar: Calendar) {
        let days = DaySpans(covering: interval, calendar: calendar)
        var timed: [[ClosedRange<Date>]] = Array(repeating: [], count: days.count)
        var allDay = Array(repeating: 0, count: days.count)
        for event in events {
            for index in days.indices(touchedBy: event) {
                if event.isAllDay {
                    allDay[index] += 1
                } else {
                    timed[index].append(days.clip(event, to: index))
                }
            }
        }
        self.days = Dictionary(uniqueKeysWithValues: days.days.indices.map { index in
            let load = CalendarDayLoad(bookedHours: timed[index].unionLength / 3_600, timedEvents: timed[index].count, allDayEvents: allDay[index])
            return (days.days[index], load)
        })
    }

    /// The load of `day`, or `nil` when it lies outside the span read.
    public subscript(day: CalendarDay) -> CalendarDayLoad? {
        days[day]
    }
}

/// The days a span touches, each as the day it names and when it begins and ends.
private struct DaySpans {
    /// The days, oldest first.
    let days: [CalendarDay]
    /// When each day begins; the one after the last is when the last ends.
    private let starts: [Date]

    /// The days `interval` touches in `calendar`.
    init(covering interval: DateInterval, calendar: Calendar) {
        let last = interval.duration > 0 ? interval.end.addingTimeInterval(-1) : interval.start
        var starts: [Date] = []
        var start = calendar.startOfDay(for: interval.start)
        while start <= last {
            starts.append(start)
            // A day always ends; should a calendar ever say otherwise, the span stops at that day
            // rather than looping.
            guard let next = calendar.date(byAdding: .day, value: 1, to: start), next > start else { break }
            start = next
        }
        starts.append(start)
        self.starts = starts
        days = starts.dropLast().map { CalendarDay($0, in: calendar) }
    }

    /// How many days there are.
    var count: Int {
        days.count
    }

    /// The indices of the days `event` takes place on: those it overlaps, or the one it starts in
    /// when it takes no time.
    func indices(touchedBy event: CalendarEvent) -> Range<Int> {
        // The first day that ends after the event starts.
        let first = (starts.dropFirst().firstIndex { $0 > event.start } ?? starts.endIndex) - 1
        guard first < count else { return count ..< count }
        // One that ends before it starts counts as one of no length.
        guard event.end > event.start else {
            return starts[first] <= event.start ? first ..< first + 1 : first ..< first
        }
        // The first day that begins at or after the event ends.
        let afterLast = starts.dropLast().firstIndex { $0 >= event.end } ?? count
        return first ..< max(first, afterLast)
    }

    /// `event`'s span cut to the day at `index`.
    func clip(_ event: CalendarEvent, to index: Int) -> ClosedRange<Date> {
        let start = max(event.start, starts[index])
        let end = min(event.end, starts[index + 1])
        return start ... max(start, end)
    }
}

extension [ClosedRange<Date>] {
    /// The seconds the spans cover together, a second two of them share counted once.
    ///
    /// - Complexity: O(*n* log *n*).
    fileprivate var unionLength: TimeInterval {
        var total: TimeInterval = 0
        var current: ClosedRange<Date>?
        for span in sorted(by: { $0.lowerBound < $1.lowerBound }) {
            guard let open = current, span.lowerBound <= open.upperBound else {
                total += current.map { $0.upperBound.timeIntervalSince($0.lowerBound) } ?? 0
                current = span
                continue
            }
            current = open.lowerBound ... Swift.max(open.upperBound, span.upperBound)
        }
        return total + (current.map { $0.upperBound.timeIntervalSince($0.lowerBound) } ?? 0)
    }
}
