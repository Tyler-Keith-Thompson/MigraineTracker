import BarometerService
import Foundation

/// The pressure at one moment: the readings taken then, as one.
struct Moment: Hashable, Sendable {
    /// When the readings were taken.
    let timestamp: Date
    /// Their pressure, in hectopascals.
    let hectopascals: Double

    // The median rather than the mean: it doesn't depend on the order the readings come in, and
    // copies of one reading give back that reading's pressure exactly, where a sum divided back down
    // can land a rounding away from it. Rejected: the first reading of a moment, which would make
    // the answer depend on the order of the input.
    /// The moments `readings` were taken at, each with the median pressure of the readings taken then
    /// that no other supersedes.
    ///
    /// - Parameter readings: Readings in any order.
    /// - Returns: One moment per distinct timestamp, in no set order.
    /// - Complexity: O(*n* log *n*) for *n* readings.
    static func moments(of readings: some Sequence<PressureReading>) -> [Moment] {
        Dictionary(grouping: readings.removingSuperseded(), by: \.timestamp).map { timestamp, readings in
            Moment(timestamp: timestamp, hectopascals: readings.map(\.hectopascals).sorted().median)
        }
    }

    /// How far this moment is from `date`, either way.
    func distance(to date: Date) -> TimeInterval {
        abs(timestamp.timeIntervalSince(date))
    }
}

extension PressureReading {
    /// The pressure, in hectopascals.
    fileprivate var hectopascals: Double {
        pressure.converted(to: .hectopascals).value
    }
}

extension [Double] {
    // Never called on an empty array: a moment exists only because a reading was taken then.
    /// The middle value of these sorted values, or the mean of the middle two when there is an even
    /// number of them.
    fileprivate var median: Double {
        let middle = count / 2
        return count.isMultiple(of: 2) ? (self[middle - 1] + self[middle]) / 2 : self[middle]
    }
}
