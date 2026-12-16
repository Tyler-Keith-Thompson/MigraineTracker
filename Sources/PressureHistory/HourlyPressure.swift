import BarometerService
import Foundation

/// One hour of a source's readings, summed up: the mean, lowest and highest pressure, and how many
/// readings went into them.
///
/// The history keeps the barometer's readings this way once their hour is more than 90 days old
/// (``PressureHistoryStore/compact(now:)``), at most one reading a minute, so ``count`` is the
/// minutes of the hour that held a reading.
public struct HourlyPressure: Sendable, Hashable {
    /// When the hour began, on a whole hour since 1970.
    public let start: Date
    /// The mean of the hour's pressures.
    public let mean: Measurement<UnitPressure>
    /// The lowest of the hour's pressures.
    public let minimum: Measurement<UnitPressure>
    /// The highest of the hour's pressures.
    public let maximum: Measurement<UnitPressure>
    /// How many readings the hour's figures were worked out from.
    public let count: Int
    /// Where the hour's readings came from.
    public let source: PressureSource
    /// Roughly where the person was at the hour's earliest reading that had a location, or `nil`
    /// when none had one.
    public let location: Coordinate?

    /// An hour's figures, as given.
    ///
    /// - Parameters:
    ///   - start: When the hour began.
    ///   - mean: The mean of the hour's pressures.
    ///   - minimum: The lowest of them.
    ///   - maximum: The highest of them.
    ///   - count: How many readings they were worked out from.
    ///   - source: Where the readings came from.
    ///   - location: Roughly where the person was, or `nil` when it isn't known.
    public init(
        start: Date,
        mean: Measurement<UnitPressure>,
        minimum: Measurement<UnitPressure>,
        maximum: Measurement<UnitPressure>,
        count: Int,
        source: PressureSource,
        location: Coordinate?
    ) {
        self.start = start
        self.mean = mean
        self.minimum = minimum
        self.maximum = maximum
        self.count = count
        self.source = source
        self.location = location
    }

    /// The hour as one reading: its mean, taken at its start, from its source, at its location.
    public var meanReading: PressureReading {
        PressureReading(pressure: mean, timestamp: start, source: source, location: location)
    }
}
