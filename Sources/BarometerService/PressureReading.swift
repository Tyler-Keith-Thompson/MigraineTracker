import Foundation

/// One measurement of the air pressure where the person is.
public struct PressureReading: Sendable, Hashable, Codable {
    /// The air pressure.
    public let pressure: Measurement<UnitPressure>
    /// When the pressure was measured.
    public let timestamp: Date
    /// Where the measurement came from.
    public let source: PressureSource

    /// A reading of `pressure`, measured at `timestamp` by `source`.
    ///
    /// - Parameters:
    ///   - pressure: The air pressure, in any unit of pressure.
    ///   - timestamp: When the pressure was measured.
    ///   - source: Where the measurement came from.
    public init(pressure: Measurement<UnitPressure>, timestamp: Date, source: PressureSource) {
        self.pressure = pressure
        self.timestamp = timestamp
        self.source = source
    }
}
