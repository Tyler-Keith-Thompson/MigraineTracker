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
    /// The sum of the values before each index: `sums[i]` is the sum of `values[..<i]`.
    private let sums: [Double]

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
        sums = kept.reduce(into: [0]) { sums, span in sums.append(sums[sums.count - 1] + span.value) }
    }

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

    /// How long `window`'s samples cover, overlaps counted once, each from no earlier than `lower`.
    func coveredDuration(of window: Range<Int>, from lower: TimeInterval) -> TimeInterval? {
        guard !window.isEmpty else { return nil }
        let spans = window
            .map { (start: max(starts[$0], lower), end: times[$0]) }
            .sorted { $0.start < $1.start }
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

/// One sample reduced to what the series needs.
private struct HealthSpan {
    /// When it counts from, in seconds since 1970.
    let time: TimeInterval
    /// When it began, in seconds since 1970.
    let start: TimeInterval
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
        value = sample.value
    }
}
