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
    /// When the app retrieved the reading from the weather source, for a reading from the weather
    /// source; `nil` for the barometer's readings and for the weather source's kept before the app
    /// noted it.
    ///
    /// A reading retrieved before its hour was over holds the source's estimate of an hour still in
    /// progress (``isProvisional``), which a later answer replaces (``supersedes(_:)``).
    public let retrievedAt: Date?
    /// The kind of device the barometer that took the reading is on, for a reading of the
    /// barometer's; `nil` for the weather source's and its forecast's.
    ///
    /// Of the barometer's readings of one minute, the iPhone's is kept over the iPad's
    /// (``supersedes(_:)``).
    public let deviceFamily: DeviceFamily?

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
    ///   - retrievedAt: When the app retrieved the reading from the weather source, or `nil` when
    ///     it isn't known or the reading isn't the weather source's.
    ///   - deviceFamily: The kind of device the barometer is on, for a reading of the barometer's,
    ///     ``DeviceFamily/iPhone`` when not given; passed over for another source's.
    public init(
        pressure: Measurement<UnitPressure>,
        timestamp: Date,
        source: PressureSource,
        location: Coordinate? = nil,
        conditions: WeatherConditions? = nil,
        airQuality: AirQuality? = nil,
        elevation: Measurement<UnitLength>? = nil,
        retrievedAt: Date? = nil,
        deviceFamily: DeviceFamily? = nil
    ) {
        self.pressure = pressure
        self.timestamp = timestamp
        self.source = source
        self.location = location
        self.conditions = conditions
        self.airQuality = airQuality
        self.elevation = elevation
        self.retrievedAt = retrievedAt
        // Every barometer reading has a family and no other reading has one, whatever was given:
        // a reading kept before readings carried it was the iPhone's or its watch's, as an iPad
        // recorded none then (MT-83) or few, which can't be told apart now.
        self.deviceFamily = source == .barometer ? deviceFamily ?? .iPhone : nil
    }
}

extension PressureReading {
    private enum CodingKeys: String, CodingKey {
        case pressure, timestamp, source, location, conditions, airQuality, elevation, retrievedAt, deviceFamily
    }

    // By hand so a reading decodes through the initializer, which gives a barometer reading encoded
    // before readings carried a family the iPhone's, and drops one given to another source.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            pressure: try container.decode(Measurement<UnitPressure>.self, forKey: .pressure),
            timestamp: try container.decode(Date.self, forKey: .timestamp),
            source: try container.decode(PressureSource.self, forKey: .source),
            location: try container.decodeIfPresent(Coordinate.self, forKey: .location),
            conditions: try container.decodeIfPresent(WeatherConditions.self, forKey: .conditions),
            airQuality: try container.decodeIfPresent(AirQuality.self, forKey: .airQuality),
            elevation: try container.decodeIfPresent(Measurement<UnitLength>.self, forKey: .elevation),
            retrievedAt: try container.decodeIfPresent(Date.self, forKey: .retrievedAt),
            deviceFamily: try container.decodeIfPresent(DeviceFamily.self, forKey: .deviceFamily)
        )
    }
}
