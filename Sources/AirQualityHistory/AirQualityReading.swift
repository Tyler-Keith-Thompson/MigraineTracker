import BarometerService
import Foundation

/// The air at one hour, as the air quality source gives it.
public struct AirQualityReading: Sendable, Hashable {
    /// The start of the hour, in GMT.
    public let timestamp: Date
    /// The air at the hour, each value `nil` when the source has none for it.
    public let airQuality: AirQuality

    /// The air quality `airQuality` at the hour starting at `timestamp`.
    ///
    /// - Parameters:
    ///   - timestamp: The start of the hour.
    ///   - airQuality: The air at the hour.
    public init(timestamp: Date, airQuality: AirQuality) {
        self.timestamp = timestamp
        self.airQuality = airQuality
    }
}
