import Foundation
import HealthService

/// One session of sleep: a run of records, each less than ``gap`` after the ones before it.
struct SleepSession: Hashable {
    /// When its earliest record began and its latest ended.
    let interval: DateInterval
    /// How long its records cover, overlaps counted once, in seconds.
    let asleep: TimeInterval
}

extension SleepSession {
    // The predictions' definition (TrainingSetModule's HealthLevels.sleepGap and
    // HealthSeries.longestSession), written again rather than shared. Theirs finds one session, the
    // main sleep as it could be known at a given hour, by walking back over a year's sorted samples for
    // each of nearly nine thousand hours, and passes over a night still under way; a chart wants every
    // session of the span at once, the one under way as far as it is recorded. One function for both
    // would carry the other's rules as flags, and a module for the two-hour gap alone would couple
    // them for one number. HealthTimelineAgreementTests hold the two to one answer.
    /// The longest break between two records of one session, exclusive: 2 hours.
    static let gap: TimeInterval = 2 * 60 * 60

    /// The sessions `records` make, earliest first.
    ///
    /// - Parameter records: The spans asleep, in any order, overlaps and repeats included.
    /// - Complexity: O(*n* log *n*) for *n* records.
    static func sessions(of records: [DateInterval]) -> [SleepSession] {
        records.sorted { $0.start < $1.start }.reduce(into: []) { sessions, record in
            guard let last = sessions.last, record.start.timeIntervalSince(last.interval.end) < gap else {
                sessions.append(SleepSession(interval: record, asleep: record.duration))
                return
            }
            // The records come by start, so all that is new of this one lies past the session's end.
            let end = max(last.interval.end, record.end)
            let added = end.timeIntervalSince(max(last.interval.end, record.start))
            sessions[sessions.count - 1] = SleepSession(
                interval: DateInterval(start: last.interval.start, end: end),
                asleep: last.asleep + added
            )
        }
    }
}

extension HealthSample {
    // As TrainingSetModule's HealthSpan drops them.
    /// The time the sample covers, or `nil` for a damaged one: a value that isn't finite, a date not
    /// between `Date.distantPast` and `Date.distantFuture`, or an end before its start.
    var validInterval: DateInterval? {
        let dates = Date.distantPast ... Date.distantFuture
        guard value.isFinite, dates.contains(start), dates.contains(end), end >= start else { return nil }
        return DateInterval(start: start, end: end)
    }
}
