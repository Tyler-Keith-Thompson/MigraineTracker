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
    /// The rest of the weather at the hour, for a reading from the weather source; `nil` for the
    /// barometer's readings, and for the weather source's kept before the app asked it for more
    /// than the pressure.
    public let conditions: WeatherConditions?
    /// The air at the hour, for a reading from the weather source the air quality source was asked
    /// about too; `nil` for the barometer's readings, for the weather source's kept before the app
    /// asked about the air, and for those it couldn't ask about.
    public let airQuality: AirQuality?
    /// The ground's height above sea level at ``location``, for a reading from the weather source,
    /// which gives the height of the place it was asked about; `nil` for the barometer's readings and
    /// for the weather source's kept before the app read the height.
    public let elevation: Measurement<UnitLength>?

    /// A reading of `pressure`, measured at `timestamp` by `source`, at `location` if it is known.
    ///
    /// - Parameters:
    ///   - pressure: The air pressure, in any unit of pressure.
    ///   - timestamp: When the pressure was measured.
    ///   - source: Where the measurement came from.
    ///   - location: Roughly where the person was, or `nil` when it isn't known.
    ///   - conditions: The rest of the weather at the hour, or `nil` when the source gave none.
    ///   - airQuality: The air at the hour, or `nil` when the air quality source wasn't asked.
    ///   - elevation: The ground's height above sea level at `location`, or `nil` when it isn't
    ///     known.
    public init(
        pressure: Measurement<UnitPressure>,
        timestamp: Date,
        source: PressureSource,
        location: Coordinate? = nil,
        conditions: WeatherConditions? = nil,
        airQuality: AirQuality? = nil,
        elevation: Measurement<UnitLength>? = nil
    ) {
        self.pressure = pressure
        self.timestamp = timestamp
        self.source = source
        self.location = location
        self.conditions = conditions
        self.airQuality = airQuality
        self.elevation = elevation
    }
}
