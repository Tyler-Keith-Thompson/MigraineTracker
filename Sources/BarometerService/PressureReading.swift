import Foundation

/// One measurement of the air pressure where the person is.
public struct PressureReading: Sendable, Hashable, Codable {
    /// The air pressure.
    public let pressure: Measurement<UnitPressure>
    /// When the pressure was measured.
    public let timestamp: Date
    /// Where the measurement came from.
    public let source: PressureSource
    /// Roughly where the person was when the pressure was measured, or `nil` when the app had no
    /// location to go with it.
    public let location: Coordinate?

    /// A reading of `pressure`, measured at `timestamp` by `source`, at `location` if it is known.
    ///
    /// - Parameters:
    ///   - pressure: The air pressure, in any unit of pressure.
    ///   - timestamp: When the pressure was measured.
    ///   - source: Where the measurement came from.
    ///   - location: Roughly where the person was, or `nil` when it isn't known.
    public init(pressure: Measurement<UnitPressure>, timestamp: Date, source: PressureSource, location: Coordinate? = nil) {
        self.pressure = pressure
        self.timestamp = timestamp
        self.source = source
        self.location = location
    }
}
