import Foundation

// Kept in fixed units, whatever unit the person reads: a threshold typed in inches of mercury or
// degrees Fahrenheit is converted once, where it is typed, so the store, the sync and the check
// never meet a unit.
/// One condition of a ``Hunch``: a series, what of it is read at an hour (its level or its change
/// over the hours before), and how that compares with a threshold.
///
/// The threshold is in the series' unit: hectopascals for the weather's sea-level pressure and the
/// barometer's, degrees Celsius for the temperature, percentage points for the relative humidity, and
/// the index for the US Air Quality Index. For a change, it is a size, never below 0: the change
/// falls by at least it (``Direction/atOrBelow``) or rises by at least it (``Direction/atOrAbove``).
public struct HunchCondition: Sendable, Hashable {
    /// What a condition reads.
    public enum Series: Sendable, Hashable, CaseIterable {
        /// The weather source's sea-level pressure, in hectopascals.
        case weatherPressure
        /// The barometer's pressure where the person was, in hectopascals.
        case barometer
        /// The weather source's temperature, in degrees Celsius.
        case temperature
        /// The weather source's relative humidity, in percent.
        case relativeHumidity
        /// The air quality source's US Air Quality Index.
        case usAirQualityIndex
    }

    /// What of a series a condition reads at an hour.
    public enum Measure: Sendable, Hashable, CaseIterable {
        /// Its value at the hour.
        case level
        /// Its value at the hour less its value 3 hours before.
        case threeHourChange
        /// Its value at the hour less its value 6 hours before.
        case sixHourChange
        /// Its value at the hour less its value 12 hours before.
        case twelveHourChange
        /// Its value at the hour less its value 24 hours before.
        case twentyFourHourChange

        /// The hours a change is read over, or `nil` for the level.
        public var hours: Int? {
            switch self {
            case .level: nil
            case .threeHourChange: 3
            case .sixHourChange: 6
            case .twelveHourChange: 12
            case .twentyFourHourChange: 24
            }
        }
    }

    /// Which side of the threshold a condition holds on.
    public enum Direction: Sendable, Hashable, CaseIterable {
        /// A level at or below the threshold, or a change falling by at least it.
        case atOrBelow
        /// A level at or above the threshold, or a change rising by at least it.
        case atOrAbove
    }

    /// The series it reads.
    public let series: Series
    /// What of the series it reads.
    public let measure: Measure
    /// Which side of the threshold it holds on.
    public let direction: Direction
    /// The threshold, in the series' unit; a size, never below 0, for a change.
    public let threshold: Double

    /// A condition on `measure` of `series`, holding on the `direction` side of `threshold`.
    ///
    /// - Parameters:
    ///   - series: The series it reads.
    ///   - measure: What of the series it reads.
    ///   - direction: Which side of the threshold it holds on.
    ///   - threshold: The threshold, in the series' unit; for a change, how far it falls or rises.
    /// - Throws: ``InvalidHunchCondition/nonFiniteThreshold`` for a threshold that isn't a finite
    ///   number, or ``InvalidHunchCondition/negativeChange`` for a change's threshold below 0.
    public init(series: Series, measure: Measure, direction: Direction, threshold: Double) throws(InvalidHunchCondition) {
        guard threshold.isFinite else { throw .nonFiniteThreshold }
        guard measure == .level || threshold >= 0 else { throw .negativeChange }
        self.series = series
        self.measure = measure
        self.direction = direction
        self.threshold = threshold
    }

    /// Whether the condition holds where its measure of its series is `value`: never for a value
    /// that isn't a finite number.
    ///
    /// - Parameter value: The level, or the change, in the series' unit.
    public func holds(at value: Double) -> Bool {
        guard value.isFinite else { return false }
        let bound = measure == .level ? threshold : threshold * (direction == .atOrBelow ? -1 : 1)
        return direction == .atOrBelow ? value <= bound : value >= bound
    }
}

/// Why a threshold doesn't make a ``HunchCondition``.
public enum InvalidHunchCondition: Error, Sendable, Hashable {
    /// The threshold isn't a finite number.
    case nonFiniteThreshold
    /// The threshold of a change is below 0: a change's direction says which way it goes, and its
    /// threshold how far.
    case negativeChange
}
