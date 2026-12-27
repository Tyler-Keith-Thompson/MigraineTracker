import Foundation
import HealthService

/// One kind of Health data's samples, each at the moment it counts from, ready for the windows the
/// features read: sums, means, the latest value and counts over any span in O(log *n*).
struct HealthSeries {
    // Sorted arrays with prefix sums rather than a scan per example: a year of hourly quantities is
    // nearly nine thousand samples a kind, read for each of nearly nine thousand hours.
    /// When each sample counts from, in seconds since 1970, rising.
    private let times: [TimeInterval]
    /// Each sample's value, in the order of `times`; of samples at one moment, the lowest first.
    private let values: [Double]
    /// When each sample began, in seconds since 1970, in the order of `times`.
    private let starts: [TimeInterval]
    /// The latest end of the samples before each index: `latestEnds[i]` is the latest end of
    /// those at `..<i`, `-infinity` for none.
    private let latestEnds: [TimeInterval]
    /// The sum of the values before each index: `sums[i]` is the sum of `values[..<i]`.
    private let sums: [Double]
    /// How long the longest sample runs from its start to the moment it counts from.
    private let longestSample: TimeInterval

    /// The series of `samples`, each counting from its end when `countsFromEnd`, else from its
    /// start; a damaged sample is left out.
    ///
    /// - Complexity: O(*n* log *n*) for *n* samples.
    init(_ samples: [HealthSample], countsFromEnd: Bool) {
        let kept = samples
            .compactMap { HealthSpan($0, countsFromEnd: countsFromEnd) }
            .sorted { ($0.time, $0.value) < ($1.time, $1.value) }
        times = kept.map(\.time)
        values = kept.map(\.value)
        starts = kept.map(\.start)
        latestEnds = kept.reduce(into: [-TimeInterval.infinity]) { ends, span in ends.append(max(ends[ends.count - 1], span.end)) }
        sums = kept.reduce(into: [0]) { sums, span in sums.append(sums[sums.count - 1] + span.value) }
        longestSample = kept.map { $0.time - $0.start }.max() ?? 0
    }

    /// Whether the series holds no sample.
    var isEmpty: Bool { times.isEmpty }

    /// The samples that count from after `lower` and no later than `upper`.
    func window(after lower: TimeInterval, through upper: TimeInterval) -> Range<Int> {
        let first = Self.firstIndex(in: times) { $0 > lower }
        let end = Self.firstIndex(in: times) { $0 > upper }
        return first ..< max(first, end)
    }

    /// The sum of `window`'s values, or `nil` when it holds none.
    func sum(of window: Range<Int>) -> Double? {
        window.isEmpty ? nil : sums[window.upperBound] - sums[window.lowerBound]
    }

    /// The mean of `window`'s values, or `nil` when it holds none.
    func mean(of window: Range<Int>) -> Double? {
        sum(of: window).map { $0 / Double(window.count) }
    }

    /// How many samples `window` holds, or `nil` when none.
    func count(of window: Range<Int>) -> Int? {
        window.isEmpty ? nil : window.count
    }

    /// The highest of `window`'s values, or `nil` when it holds none.
    ///
    /// - Complexity: O(*w*) for the *w* samples in `window`.
    func maximum(of window: Range<Int>) -> Double? {
        values[window].max()
    }

    /// The lowest of `window`'s values, or `nil` when it holds none.
    ///
    /// - Complexity: O(*w*) for the *w* samples in `window`.
    func minimum(of window: Range<Int>) -> Double? {
        values[window].min()
    }

    /// The latest end of the samples that count from `time` or before, or `nil` when none does; for
    /// a series whose samples count from their start, whether one runs to `time` or after.
    func latestEnd(countingBy time: TimeInterval) -> TimeInterval? {
        let end = latestEnds[Self.firstIndex(in: times) { $0 > time }]
        return end.isFinite ? end : nil
    }

    /// How long the samples that ended by `time` cover of `span`, overlaps counted once, or `nil`
    /// when none of them overlaps it; for a series whose samples count from their end.
    ///
    /// - Complexity: O(*k* log *k*) for the *k* samples that end from the span's start to `time`.
    func coveredDuration(of span: ClosedRange<TimeInterval>, endedBy time: TimeInterval) -> TimeInterval? {
        let clipped = overlapping(span, endedBy: time).map { (start: max($0.start, span.lowerBound), end: min($0.end, span.upperBound)) }
        return clipped.isEmpty ? nil : Self.coveredDuration(of: clipped)
    }

    /// How long `span` and the samples that ended by `time` and overlap or touch it cover together,
    /// overlaps counted once; for a series whose samples count from their end.
    ///
    /// - Complexity: O(*k* log *k*) for the *k* samples that end from the span's start to `time`.
    func coveredDuration(joining span: ClosedRange<TimeInterval>, endedBy time: TimeInterval) -> TimeInterval {
        Self.coveredDuration(of: [(start: span.lowerBound, end: span.upperBound)] + overlapping(span, endedBy: time))
    }

    /// The samples that ended by `time`, from `span`'s start or later, and began by its end.
    private func overlapping(_ span: ClosedRange<TimeInterval>, endedBy time: TimeInterval) -> [(start: TimeInterval, end: TimeInterval)] {
        window(after: span.lowerBound.nextDown, through: time)
            .filter { starts[$0] <= span.upperBound }
            .map { (start: starts[$0], end: times[$0]) }
    }

    /// The value of `window`'s latest sample, the lowest of those at that moment, or `nil` when it
    /// holds none.
    func latest(in window: Range<Int>) -> Double? {
        guard let last = window.last else { return nil }
        let time = times[last]
        return values[Self.firstIndex(in: times) { $0 >= time }]
    }

    /// The moment `window`'s latest sample counts from, or `nil` when it holds none.
    func latestTime(in window: Range<Int>) -> TimeInterval? {
        window.last.map { times[$0] }
    }

    /// Whether any of `window`'s values is above 0.
    func holdsPositive(_ window: Range<Int>) -> Bool {
        values[window].contains { $0 > 0 }
    }

    // Sessions rather than the time asleep in the 24 hours up to the hour: a night recorded as one
    // sample would be cut at the window's start, so an hour in the small hours, the night still under
    // way, read as the few hours of the night before that fell inside it, short, while the same hour
    // on a day a migraine woke the person read the whole night. The longest session rather than the
    // latest, so a nap doesn't stand for the night. A session under way at the hour, one with a
    // sample begun by the hour and not yet over, isn't over yet, as a prediction then would see, so
    // it doesn't count and the hour reads the one before it, or nothing past `span`. Rejected: the
    // latest session (a nap would stand for the night), a shortest length for a main sleep (a night
    // cut short under it would read as no answer, so whether an hour had one would depend on how
    // short the sleep was), and samples begun after the hour deciding whether a session is over
    // (what came after the hour would count).
    /// The session with the longest time asleep of the samples that ended in the `span` up to
    /// `time`, the later of a tie, or `nil` when none did; for a series whose samples count from
    /// their end, as the sleep's do.
    ///
    /// A session is a run of samples each less than `gap` after the ones before it, overlaps counted
    /// once. It counts once it is over: every sample of it ended by `time`, and none begun by then
    /// still runs.
    ///
    /// - Complexity: O(*k* log *k*) for the *k* samples it reads: those of the sessions that end in
    ///   the `span` up to `time` or are under way then, and those that end within the longest
    ///   sample's length after `time`.
    func longestSession(endingWithin span: TimeInterval, before time: TimeInterval, joiningGapsUnder gap: TimeInterval) -> SleepSession? {
        let ended = Self.firstIndex(in: times) { $0 > time }
        let underWayStart = (ended ..< Self.firstIndex(in: times) { $0 > time + longestSample })
            .filter { starts[$0] <= time }
            .map { starts[$0] }
            .min()
        // The samples the session under way at `time` holds are passed over.
        var last = underWayStart.map { sessionStart(last: ended - 1, earliest: $0, gap: gap) - 1 } ?? ended - 1
        var longest: SleepSession?
        while last >= 0, times[last] > time - span {
            let first = sessionStart(last: last, earliest: starts[last], gap: gap)
            let asleep = coveredDuration(of: first ..< last + 1)
            if asleep > longest?.asleep ?? -.infinity {
                // The samples are by end, so the last ends the session.
                longest = SleepSession(start: starts[first ... last].min() ?? starts[last], end: times[last], asleep: asleep)
            }
            last = first - 1
        }
        return longest
    }

    /// The first index of the session whose latest sample is at `last` and which reaches back to
    /// `earliest`: samples are taken back, latest first, while each ends less than `gap` before the
    /// earliest start taken.
    private func sessionStart(last: Int, earliest: TimeInterval, gap: TimeInterval) -> Int {
        var first = last + 1
        var reach = earliest
        // The samples are by end, so once one ends too early, every one before it does too.
        while first > 0, times[first - 1] > reach - gap {
            first -= 1
            reach = min(reach, starts[first])
        }
        return first
    }

    /// How long `window`'s samples cover, overlaps counted once.
    private func coveredDuration(of window: Range<Int>) -> TimeInterval {
        Self.coveredDuration(of: window.map { (start: starts[$0], end: times[$0]) })
    }

    /// How long `spans` cover, overlaps counted once.
    private static func coveredDuration(of spans: [(start: TimeInterval, end: TimeInterval)]) -> TimeInterval {
        let spans = spans.sorted { $0.start < $1.start }
        var covered: TimeInterval = 0
        var reach = -TimeInterval.infinity
        for span in spans where span.end > reach {
            covered += span.end - max(span.start, reach)
            reach = span.end
        }
        return covered
    }

    /// The moments the samples above 0 count from that start a run: each one more than `gap` after
    /// the one before it, rising.
    func runStarts(apart gap: TimeInterval) -> [TimeInterval] {
        let positive = zip(times, values).filter { $0.1 > 0 }.map(\.0)
        return zip(positive.indices, positive).compactMap { index, time in
            index == 0 || time - positive[index - 1] > gap ? time : nil
        }
    }

    /// The first index of `times` whose time satisfies `isPast`, which is false then true along
    /// them, or `times.count` when none does.
    static func firstIndex(in times: [TimeInterval], where isPast: (TimeInterval) -> Bool) -> Int {
        var low = 0
        var high = times.count
        while low < high {
            let middle = (low + high) / 2
            if isPast(times[middle]) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}

/// One session of sleep: a run of records each less than a gap after the ones before it.
struct SleepSession: Hashable {
    /// When its earliest record began, in seconds since 1970.
    let start: TimeInterval
    /// When its latest record ended, in seconds since 1970.
    let end: TimeInterval
    /// How long its records cover, overlaps counted once, in seconds.
    let asleep: TimeInterval
}

/// One sample reduced to what the series needs.
private struct HealthSpan {
    /// When it counts from, in seconds since 1970.
    let time: TimeInterval
    /// When it began, in seconds since 1970.
    let start: TimeInterval
    /// When it ended, in seconds since 1970.
    let end: TimeInterval
    /// Its value.
    let value: Double

    /// The span of `sample`, counting from its end when `countsFromEnd`, else its start; or `nil`
    /// when its value isn't finite, a date isn't between `Date.distantPast` and
    /// `Date.distantFuture`, or it ends before it starts.
    init?(_ sample: HealthSample, countsFromEnd: Bool) {
        let start = sample.start.timeIntervalSince1970
        let end = sample.end.timeIntervalSince1970
        guard sample.value.isFinite, Sample.dates.contains(start), Sample.dates.contains(end), end >= start else {
            return nil
        }
        time = countsFromEnd ? end : start
        self.start = start
        self.end = end
        value = sample.value
    }
}
