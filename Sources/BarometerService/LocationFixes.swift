import Foundation

// An hour either way: the iPhone records its location with the first reading of each minute it
// reads, and the watch's readings, which carry none, arrive between those; a person rarely
// travels more than the same-place distance and back within an hour without the iPhone reading
// on the way. Longer, and the fix says little about where the reading was taken.
/// Where a device was, as a list of located moments (fixes), oldest first, and where it most likely
/// was at another moment: at the nearest fix in time within an hour.
///
/// ```swift
/// let fixes = LocationFixes([(nineAM, home), (elevenAM, office)])
/// fixes.nearest(to: nineThirty)  // home
/// ```
public struct LocationFixes: Sendable {
    /// How far in time a fix may be from the moment it places: an hour, either way.
    public static let window: TimeInterval = 60 * 60

    private let times: [TimeInterval]
    private let locations: [Coordinate]

    /// The fixes of `fixes`, in any order; a fix whose time isn't a number is passed over.
    ///
    /// - Parameter fixes: Each fix's time and location.
    /// - Complexity: O(*n* log *n*) for *n* fixes.
    public init(_ fixes: some Sequence<(Date, Coordinate)>) {
        let sorted = fixes
            .filter { $0.0.timeIntervalSinceReferenceDate.isFinite }
            .sorted { $0.0 < $1.0 }
        times = sorted.map(\.0.timeIntervalSinceReferenceDate)
        locations = sorted.map(\.1)
    }

    /// The location of the fix nearest `date` in time, within ``window``; of two as near, the
    /// earlier.
    ///
    /// - Parameter date: The moment to place.
    /// - Returns: The location, or `nil` when no fix is within an hour of `date` or its time isn't
    ///   a number.
    /// - Complexity: O(log *n*) for *n* fixes.
    public func nearest(to date: Date) -> Coordinate? {
        let time = date.timeIntervalSinceReferenceDate
        guard time.isFinite else { return nil }
        // The first fix at or after the moment, by binary search.
        var low = 0
        var high = times.count
        while low < high {
            let middle = (low + high) / 2
            if times[middle] < time {
                low = middle + 1
            } else {
                high = middle
            }
        }
        let candidates = [low - 1, low].filter { times.indices.contains($0) && abs(times[$0] - time) <= Self.window }
        // The earlier comes first, so a tie keeps it.
        return candidates.min { abs(times[$0] - time) < abs(times[$1] - time) }.map { locations[$0] }
    }
}

extension Sequence<PressureReading> {
    // A reading without a location (the watch's, or one taken while the location was being found)
    // takes its own device's nearest fix, never another device's, as the two may be apart.
    /// Where each reading was taken, in the order given: a reading's own location, or for the
    /// barometer's without one, the nearest location among the barometer's readings of its device
    /// family within ``LocationFixes/window``; `nil` when none is.
    ///
    /// - Complexity: O(*n* log *n*) for *n* readings.
    public func places() -> [Coordinate?] {
        let readings = Array(self)
        let fixes = Dictionary(grouping: readings.filter { $0.source == .barometer && $0.location != nil }, by: \.deviceFamily)
            .mapValues { readings in LocationFixes(readings.compactMap { reading in reading.location.map { (reading.timestamp, $0) } }) }
        return readings.map { reading in
            guard reading.location == nil, reading.source == .barometer else { return reading.location }
            return fixes[reading.deviceFamily]?.nearest(to: reading.timestamp)
        }
    }
}
