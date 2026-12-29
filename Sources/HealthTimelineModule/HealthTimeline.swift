import Foundation
import HealthService

/// The person's nights of sleep and days of heart rate variability over a span of time, as a chart
/// draws them: a mark a day, or past ``longestDailySpan`` a mark a week.
///
/// A night is the longest session of sleep that ended in a day of the person's calendar, a session
/// being a run of records less than two hours apart, so a nap doesn't stand for a night. A day's heart
/// rate variability is the mean of the samples that began in it. A day or a week with nothing recorded
/// has no mark, never a mark of zero, and nothing past the span's end counts: a session still going on
/// is as long as it is recorded so far.
///
/// Each mark carries what was usual for the person then (``Mark/usual``), the median of the nights or
/// days of the 30 days before it, so a short night or a low day can be told from an ordinary one.
///
/// ```swift
/// let samples = try await health.healthSamples(
///     of: [.sleep, .heartRateVariability],
///     in: HealthTimeline.readingInterval(for: week, calendar: calendar)
/// ).execute()
/// let timeline = HealthTimeline(samples, over: week, calendar: calendar)
/// ```
public struct HealthTimeline: Hashable, Sendable {
    /// The span the marks are drawn over.
    public let span: DateInterval
    /// Whether each mark stands for a day or a week.
    public let grain: Grain
    /// The nights, oldest first, each valued in hours asleep.
    public let nights: [Mark]
    /// The days' heart rate variability, oldest first, in milliseconds.
    public let heartRateVariability: [Mark]

    // A phone's plot is about 300 points wide: past three months a day is under 4 points and a night
    // little over 1, too thin to tell from the next.
    /// The longest span drawn with a mark a day, 92 days: three months of the calendar.
    public static let longestDailySpan: TimeInterval = 92 * 86_400

    /// The nights and days `samples` hold over `span`.
    ///
    /// - Parameters:
    ///   - samples: The samples of ``/HealthService/HealthDataType/sleep`` and
    ///     ``/HealthService/HealthDataType/heartRateVariability`` over
    ///     ``readingInterval(for:calendar:)``; a damaged one is left out, as is any other kind.
    ///   - span: The span the marks are drawn over, up to now.
    ///   - calendar: The person's calendar, in their time zone.
    /// - Complexity: O(*n* log *n*) for *n* samples.
    public init(_ samples: HealthSamples, over span: DateInterval, calendar: Calendar) {
        let grain = Grain(of: span)
        let firstDay = Self.firstDay(for: span, calendar: calendar)
        // Up to the span's end, which is now: a session under way there is as long as it is so far.
        let asleep = samples[.sleep].compactMap(\.validInterval).filter { $0.start < span.end }.map { record in
            DateInterval(start: record.start, end: min(record.end, span.end))
        }
        // The longest of a day's sessions, the later of a tie, as the predictions pick a main sleep. A
        // session of no length says nothing of the night.
        let nights = Dictionary(grouping: SleepSession.sessions(of: asleep).filter { $0.asleep > 0 }) { session in
            calendar.startOfDay(for: session.interval.end)
        }
        .compactMapValues { sessions in sessions.max { ($0.asleep, $0.interval.end) < ($1.asleep, $1.interval.end) } }
        .compactMap { day, session in
            Mark(interval: session.interval, days: calendar.day(from: day), value: session.asleep / 3_600, span: span)
        }
        // By the day each began in: an hour's mean from before midnight is the day before's.
        let began = samples[.heartRateVariability].filter { $0.validInterval != nil && $0.start < span.end }
        let days = Dictionary(grouping: began) { calendar.startOfDay(for: $0.start) }
            .map { day, samples in
                let days = calendar.day(from: day)
                return Mark(interval: days.ending(by: span.end), days: days, value: samples.map(\.value).mean, span: span)
            }
        self.span = span
        self.grain = grain
        self.nights = nights.marks(by: grain, from: firstDay, over: span, calendar: calendar)
        heartRateVariability = days.marks(by: grain, from: firstDay, over: span, calendar: calendar)
    }

    /// The span to read samples over so that every night and day a timeline over `span` holds is
    /// whole and has the days its usual value is read from: from ``usualDays`` days and one more before
    /// the first day it looks at, to the span's end.
    ///
    /// - Parameters:
    ///   - span: The span the marks are drawn over.
    ///   - calendar: The person's calendar, in their time zone.
    /// - Returns: The span, starting before `span` does.
    public static func readingInterval(for span: DateInterval, calendar: Calendar) -> DateInterval {
        // The first mark's usual value reads the days before it, and a day more is for the night that
        // ended in the first of those and began the evening before it.
        let first = calendar.firstUsualDay(before: firstDay(for: span, calendar: calendar))
        return DateInterval(start: min(first.addingTimeInterval(-86_400), span.start), end: span.end)
    }

    // The day before the span starts too, as a moment in the span's first hours is told the night that
    // ended up to 24 hours before it, whether or not the chart has room to draw it.
    /// The first day whose night and heart rate variability count: the one 24 hours before the span
    /// starts, or by the week the first of the week it starts in.
    private static func firstDay(for span: DateInterval, calendar: Calendar) -> Date {
        switch Grain(of: span) {
        case .day: calendar.startOfDay(for: span.start.addingTimeInterval(-86_400))
        case .week: calendar.week(of: span.start).start
        }
    }

    /// The night a person looking at `date` is told: the one holding it, else the last that ended in
    /// the 24 hours before it; by the week, the week holding it. `nil` when there is none.
    public func night(at date: Date) -> Mark? {
        switch grain {
        case .day: nights.last { $0.interval.start <= date }.flatMap { date.timeIntervalSince($0.interval.end) <= 86_400 ? $0 : nil }
        case .week: nights.first { $0.days.start <= date && date < $0.days.end }
        }
    }

    /// The heart rate variability of the day holding `date`, or by the week of the week holding it, or
    /// `nil` when none was recorded in it.
    public func heartRateVariability(at date: Date) -> Mark? {
        heartRateVariability.first { $0.days.start <= date && date < $0.days.end }
    }
}

extension HealthTimeline {
    /// What one mark stands for.
    public enum Grain: Hashable, Sendable {
        /// A night or a day.
        case day
        /// The mean of a week's recorded nights or days.
        case week

        /// The grain a timeline over `span` is drawn by.
        init(of span: DateInterval) {
            self = span.duration > HealthTimeline.longestDailySpan ? .week : .day
        }
    }

    /// One night, one day, or one week's mean.
    public struct Mark: Hashable, Sendable {
        /// The time it covers, up to the end of the timeline's span: a night from its first record to
        /// its last, a day or a week whole.
        public let interval: DateInterval
        /// The calendar days it stands for: the day the night ended in, the day, or the week.
        public let days: DateInterval
        /// The hours asleep, or the milliseconds of heart rate variability.
        public let value: Double
        // A week's is the one its first day has, so none of its own days is in what it is compared with.
        /// What was usual for the person then: the median of the nights or days recorded in the
        /// ``HealthTimeline/usualDays`` days before the first of ``days``, or `nil` with fewer than
        /// ``HealthTimeline/fewestUsualDays`` of them.
        public let usual: Double?
        /// The part of ``interval`` inside the timeline's span, or `nil` when none is, as for a night
        /// that ended before it, which the chart leaves out.
        public let drawn: DateInterval?

        /// Whether ``value`` is ``HealthTimeline/wellBelowUsualShare`` of ``usual`` or less; `false` with no
        /// usual value.
        public var isWellBelowUsual: Bool {
            usual.map { value <= $0 * HealthTimeline.wellBelowUsualShare } ?? false
        }

        init(interval: DateInterval, days: DateInterval, value: Double, usual: Double? = nil, span: DateInterval) {
            self.interval = interval
            self.days = days
            self.value = value
            self.usual = usual
            drawn = interval.intersection(with: span).flatMap { $0.duration > 0 ? $0 : nil }
        }
    }
}

extension [HealthTimeline.Mark] {
    /// These nights or days from `firstDay` on, oldest first, or the mean of each week's of them, each with
    /// its usual value, which the ones before `firstDay` count towards.
    ///
    /// - Complexity: O(*n* × *m*) for *n* of these and *m* marks.
    fileprivate func marks(
        by grain: HealthTimeline.Grain, from firstDay: Date, over span: DateInterval, calendar: Calendar
    ) -> [HealthTimeline.Mark] {
        let shown = filter { $0.days.start >= firstDay }
        switch grain {
        case .day:
            return shown
                .map { mark in
                    let usual = usual(before: mark.days.start, calendar: calendar)
                    return HealthTimeline.Mark(interval: mark.interval, days: mark.days, value: mark.value, usual: usual, span: span)
                }
                .sorted { $0.days.start < $1.days.start }
        case .week:
            return Dictionary(grouping: shown) { calendar.week(of: $0.days.start) }
                .map { week, marks in
                    // By day, so the sum, and so the mean's last digit, doesn't turn on a dictionary's order.
                    let values = marks.sorted { $0.days.start < $1.days.start }.map(\.value)
                    let usual = usual(before: week.start, calendar: calendar)
                    return HealthTimeline.Mark(interval: week.ending(by: span.end), days: week, value: values.mean, usual: usual, span: span)
                }
                .sorted { $0.days.start < $1.days.start }
        }
    }
}

extension [Double] {
    /// The mean of these, one at least.
    fileprivate var mean: Double {
        reduce(0, +) / Double(count)
    }
}

extension DateInterval {
    /// The part of this span before `end`, which is inside it.
    fileprivate func ending(by end: Date) -> DateInterval {
        DateInterval(start: start, end: Swift.min(self.end, end))
    }
}

extension Calendar {
    // A calendar gives every date a day and a week; the seconds stand in for a date beyond its range,
    // which no sample's is.
    /// The day that starts at `start`: 23 or 25 hours across a change of daylight saving time.
    fileprivate func day(from start: Date) -> DateInterval {
        dateInterval(of: .day, for: start) ?? DateInterval(start: start, duration: 86_400)
    }

    /// The week holding `date`, from the calendar's first weekday.
    fileprivate func week(of date: Date) -> DateInterval {
        dateInterval(of: .weekOfYear, for: date) ?? DateInterval(start: date, duration: 7 * 86_400)
    }
}
