import BarometerService
import Foundation

/// One thing the history keeps: a reading as it was taken, or an hour of readings summed up.
public enum PressureHistoryEntry: Sendable, Hashable {
    /// A reading as it was taken.
    case reading(PressureReading)
    /// An hour of one source's readings, summed up once the hour was more than 90 days old.
    case hourly(HourlyPressure)

    /// When the reading was taken, or when the hour began.
    public var timestamp: Date {
        switch self {
        case .reading(let reading): reading.timestamp
        case .hourly(let hourly): hourly.start
        }
    }

    /// The reading, or the hour's ``HourlyPressure/meanReading``.
    public var reading: PressureReading {
        switch self {
        case .reading(let reading): reading
        case .hourly(let hourly): hourly.meanReading
        }
    }
}
