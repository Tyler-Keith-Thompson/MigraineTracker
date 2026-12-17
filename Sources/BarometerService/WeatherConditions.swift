import Foundation

// Beside PressureReading, which carries it, until both move to the shared model module (MT-26).
// Each value is optional on its own: the weather source leaves out an hour's value for one
// variable while giving the others.
/// The weather at an hour besides its pressure, as the weather source gives it.
public struct WeatherConditions: Sendable, Hashable, Codable {
    /// The air temperature two meters above the ground.
    public let temperature: Measurement<UnitTemperature>?
    /// The relative humidity two meters above the ground, in percent: 0 through 100.
    public let relativeHumidity: Double?
    /// The dew point two meters above the ground.
    public let dewPoint: Measurement<UnitTemperature>?
    /// How warm or cold the air feels, from the temperature, the humidity, the wind and the sun.
    public let apparentTemperature: Measurement<UnitTemperature>?
    /// The mean wind speed ten meters above the ground.
    public let windSpeed: Measurement<UnitSpeed>?
    /// The fastest gusts ten meters above the ground in the hour before.
    public let windGusts: Measurement<UnitSpeed>?
    /// The rain, showers and snow, as water, that fell in the hour before.
    public let precipitation: Measurement<UnitLength>?
    /// How much of the sky clouds cover, in percent: 0 through 100.
    public let cloudCover: Double?

    /// The conditions given, each `nil` when the source has no value for it.
    ///
    /// - Parameters:
    ///   - temperature: The air temperature two meters above the ground.
    ///   - relativeHumidity: The relative humidity, in percent.
    ///   - dewPoint: The dew point.
    ///   - apparentTemperature: How warm or cold the air feels.
    ///   - windSpeed: The mean wind speed ten meters above the ground.
    ///   - windGusts: The fastest gusts in the hour before.
    ///   - precipitation: The water that fell in the hour before.
    ///   - cloudCover: How much of the sky clouds cover, in percent.
    public init(
        temperature: Measurement<UnitTemperature>? = nil,
        relativeHumidity: Double? = nil,
        dewPoint: Measurement<UnitTemperature>? = nil,
        apparentTemperature: Measurement<UnitTemperature>? = nil,
        windSpeed: Measurement<UnitSpeed>? = nil,
        windGusts: Measurement<UnitSpeed>? = nil,
        precipitation: Measurement<UnitLength>? = nil,
        cloudCover: Double? = nil
    ) {
        self.temperature = temperature
        self.relativeHumidity = relativeHumidity
        self.dewPoint = dewPoint
        self.apparentTemperature = apparentTemperature
        self.windSpeed = windSpeed
        self.windGusts = windGusts
        self.precipitation = precipitation
        self.cloudCover = cloudCover
    }
}
