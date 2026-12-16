import Foundation

// Hours are counted in GMT, as the weather source's hourly series are: whole hours since the Unix
// epoch, which GMT's hours line up with. A reading holds the hour it was taken in, so the source's
// reading for 15:00 and a reading taken at 15:40 both fill the hour from 15:00.
/// The hours of a span of time that hold no weather reading, grouped into stretches of consecutive
/// hours.
///
/// ```swift
/// let gaps = WeatherGaps(in: DateInterval(start: nine, end: noon), holding: [ten])
/// // gaps.stretches == [DateInterval(start: nine, end: ten), DateInterval(start: eleven, end: one)]
/// ```
public struct WeatherGaps: Hashable, Sendable {
    /// Each stretch of hours without a reading, oldest first: from the start of its first hour to
    /// the end of its last. Two stretches never touch, and none is shorter than an hour.
    public let stretches: [DateInterval]

    /// The stretches of `window`'s hours that none of `held` falls in.
    ///
    /// - Parameters:
    ///   - window: The span to look in. Its hours are the whole GMT hours that start within it, at
    ///     its start or its end included; a window that holds no hour's start has no gaps.
    ///   - held: When each reading already kept was taken, in any order; readings outside the
    ///     window change nothing.
    /// - Complexity: O(*h* + *n*) for *h* hours in the window and *n* readings held.
    public init(in window: DateInterval, holding held: some Sequence<Date>) {
        let heldHours = Set(held.map(\.hour))
        let lastHour = window.end.hour
        var stretches: [DateInterval] = []
        var first: Int?
        // One step past the last hour, which closes a stretch still open; none at all when the
        // window holds no hour's start.
        for hour in stride(from: window.start.hourAtOrAfter, through: lastHour + 1, by: 1) {
            let missing = hour <= lastHour && !heldHours.contains(hour)
            if missing, first == nil {
                first = hour
            } else if !missing, let start = first {
                stretches.append(DateInterval(start: Date(hour: start), end: Date(hour: hour)))
                first = nil
            }
        }
        self.stretches = stretches
    }
}

extension Date {
    /// The number of whole GMT hours since the Unix epoch at the start of the hour this falls in.
    var hour: Int {
        Int((timeIntervalSince1970 / 3_600).rounded(.down))
    }

    /// The hour this starts, or the next one when it falls inside an hour.
    var hourAtOrAfter: Int {
        Int((timeIntervalSince1970 / 3_600).rounded(.up))
    }

    /// The start of GMT hour `hour`, counted from the Unix epoch.
    init(hour: Int) {
        self.init(timeIntervalSince1970: TimeInterval(hour) * 3_600)
    }
}

extension WeatherGaps {
    /// Whether the hour `date` falls in is one of the missing hours.
    ///
    /// - Complexity: O(log *s*) for *s* stretches.
    public func contains(_ date: Date) -> Bool {
        // Stretches start and end on hour starts, so comparing the date itself gives the same answer
        // as comparing the start of its hour. The first stretch that ends after the date is the only
        // one that can hold it.
        var low = 0
        var high = stretches.count
        while low < high {
            let middle = (low + high) / 2
            if stretches[middle].end <= date {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < stretches.count && stretches[low].start <= date
    }
}
