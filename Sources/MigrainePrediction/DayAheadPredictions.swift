import Foundation

// The hours alone rather than each with its outcome: an outcome is known only a day later, and it
// changes when the person logs or deletes an entry in that day, so it is worked out each time from
// the log (scored(against:at:)). An entry a Yes logged counts like any other, so the answers need no
// place here; a No leaves a window with no entry, which is wrong as any is.
// A window that starts once the prediction's own hour has ended: a Yes to a question about now logs
// its entry in the hour the question was asked, the very hour the high risk was recorded at, so the
// questions would otherwise make the evidence that turns warnings on; and an entry in that hour may
// be an episode already under way when the risk was worked out. An entry a Yes logged still makes
// right every prediction of an earlier hour whose window holds it, as the owner asked that a Yes
// counts. Rejected: leaving the entries a Yes logged out of the scores, which the log can't tell from
// the others and which would leave a person who answers the questions with nothing to earn
// warnings by.
// At most `capacity`, newest kept: the precision rule needs 20 predictions on 10 days, and a kind
// high every hour of 10 days makes 240, so twice that always holds enough. A year at most, as the
// model learns from a year.
/// The whole hours at which a kind's risk for the next 24 hours was high with the forecast read:
/// each a prediction that an entry of the kind starts in the day after it.
public struct DayAheadPredictions: Hashable, Sendable, Codable {
    /// How long after its hour a prediction's window runs: 24 hours.
    public static let window: TimeInterval = 24 * 60 * 60
    /// How long a prediction's own hour runs, which its window starts after: an hour.
    public static let ownHour: TimeInterval = 60 * 60
    /// The most predictions kept.
    public static let capacity = 500
    /// How long a prediction is kept: a year.
    public static let keptFor: TimeInterval = 365 * 24 * 60 * 60

    /// The hours predicted at, earliest first, each once.
    public let hours: [Date]

    /// The predictions made at `hours`, none unless given.
    ///
    /// - Parameter hours: The hours predicted at, in any order; each is kept once.
    public init(hours: [Date] = []) {
        self.hours = Array(Set(hours)).sorted()
    }

    /// The predictions with one made at `hour` too, keeping the newest ``capacity`` and none more than
    /// ``keptFor`` before the latest.
    ///
    /// - Parameter hour: The whole hour the prediction is made at.
    public func recording(_ hour: Date) -> DayAheadPredictions {
        let all = Array(Set(hours + [hour])).sorted()
        let latest = all.last ?? hour
        let recent = all.filter { latest.timeIntervalSince($0) <= Self.keptFor }
        return DayAheadPredictions(hours: Array(recent.suffix(Self.capacity)))
    }

    /// Each prediction whose window has ended by `now`, right when an entry started in it, earliest
    /// first.
    ///
    /// A prediction's window runs from the end of its own hour (``ownHour`` after it) up to ``window``
    /// after it, the end not included; one whose window hasn't ended isn't scored yet.
    ///
    /// - Parameters:
    ///   - entryStarts: When each entry of the kind started, those a Yes logged included.
    ///   - now: The time the predictions are scored at.
    /// - Complexity: O((*p* + *e*) log *e*) for *p* predictions and *e* entries.
    public func scored(against entryStarts: [Date], at now: Date) -> [PredictionScore] {
        let starts = entryStarts.sorted()
        return hours.compactMap { hour in
            let end = hour.addingTimeInterval(Self.window)
            guard end <= now else { return nil }
            let first = starts.partitioningIndex { $0 >= hour.addingTimeInterval(Self.ownHour) }
            return PredictionScore(hour: hour, isRight: first < starts.endIndex && starts[first] < end)
        }
    }
}

extension Array where Element == Date {
    // A binary search: the predictions are scored against every entry of a kind at each risk.
    /// The index of the first date `belongs` holds for, which the dates are partitioned by.
    fileprivate func partitioningIndex(where belongs: (Date) -> Bool) -> Int {
        var low = startIndex
        var high = endIndex
        while low < high {
            let middle = (low + high) / 2
            if belongs(self[middle]) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}
