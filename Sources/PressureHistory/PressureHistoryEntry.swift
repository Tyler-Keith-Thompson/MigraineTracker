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

extension Sequence<PressureHistoryEntry> {
    /// These entries without the readings another reading among them supersedes
    /// (``/BarometerService/PressureReading/supersedes(_:)``), in the order they came; and, as the
    /// iPhone's barometer stands over the iPad's an hour at a time once the hour is summed up,
    /// without an iPad reading of an hour an iPhone summary holds, nor an iPad summary of an hour
    /// that holds any of the iPhone's barometer readings or summaries. Every other hourly summary
    /// stays.
    ///
    /// - Complexity: O(*n*) for *n* entries.
    public func removingSuperseded() -> [PressureHistoryEntry] {
        removingTheIPadsWhereTheIPhoneRecorded().removingSupersededReadings(\.takenReading)
    }
}

extension PressureHistoryEntry {
    /// The reading as it was taken, or nil for an hourly summary.
    fileprivate var takenReading: PressureReading? {
        guard case .reading(let reading) = self else { return nil }
        return reading
    }
}
