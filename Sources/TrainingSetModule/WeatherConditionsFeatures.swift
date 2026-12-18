extension TrainingExample {
    /// The weather source's conditions at an hour besides its pressure: each one's value and how it
    /// changed, and the precipitation's totals, in fixed units whatever the source gave.
    ///
    /// A condition is `nil` when the weather source has no value for it at the hour, as for hours
    /// kept before the app asked for the conditions. Nothing missing is filled in.
    public struct WeatherConditionsFeatures: Hashable, Sendable {
        /// The air temperature two meters above the ground, in degrees Celsius.
        public let temperature: ConditionFeatures?
        /// The dew point two meters above the ground, in degrees Celsius.
        public let dewPoint: ConditionFeatures?
        /// How warm or cold the air feels, in degrees Celsius.
        public let apparentTemperature: ConditionFeatures?
        /// The relative humidity two meters above the ground, in percent.
        public let relativeHumidity: ConditionFeatures?
        /// How much of the sky clouds cover, in percent.
        public let cloudCover: ConditionFeatures?
        /// The mean wind speed ten meters above the ground, in kilometers an hour.
        public let windSpeed: ConditionFeatures?
        /// The fastest gusts ten meters above the ground in the hour before, in kilometers an hour.
        public let windGusts: ConditionFeatures?
        /// The water that fell, in millimeters.
        public let precipitation: PrecipitationFeatures?

        /// The conditions' features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - temperature: The air temperature's features, in degrees Celsius.
        ///   - dewPoint: The dew point's features, in degrees Celsius.
        ///   - apparentTemperature: The apparent temperature's features, in degrees Celsius.
        ///   - relativeHumidity: The relative humidity's features, in percent.
        ///   - cloudCover: The cloud cover's features, in percent.
        ///   - windSpeed: The wind speed's features, in kilometers an hour.
        ///   - windGusts: The gusts' features, in kilometers an hour.
        ///   - precipitation: The precipitation's features, in millimeters.
        public init(
            temperature: ConditionFeatures? = nil,
            dewPoint: ConditionFeatures? = nil,
            apparentTemperature: ConditionFeatures? = nil,
            relativeHumidity: ConditionFeatures? = nil,
            cloudCover: ConditionFeatures? = nil,
            windSpeed: ConditionFeatures? = nil,
            windGusts: ConditionFeatures? = nil,
            precipitation: PrecipitationFeatures? = nil
        ) {
            self.temperature = temperature
            self.dewPoint = dewPoint
            self.apparentTemperature = apparentTemperature
            self.relativeHumidity = relativeHumidity
            self.cloudCover = cloudCover
            self.windSpeed = windSpeed
            self.windGusts = windGusts
            self.precipitation = precipitation
        }

        /// The features `levels` gives at `hour`.
        init(levels: ConditionLevels, at hour: Int) {
            self.init(
                temperature: ConditionFeatures(levels: levels[.temperature], at: hour),
                dewPoint: ConditionFeatures(levels: levels[.dewPoint], at: hour),
                apparentTemperature: ConditionFeatures(levels: levels[.apparentTemperature], at: hour),
                relativeHumidity: ConditionFeatures(levels: levels[.relativeHumidity], at: hour),
                cloudCover: ConditionFeatures(levels: levels[.cloudCover], at: hour),
                windSpeed: ConditionFeatures(levels: levels[.windSpeed], at: hour),
                windGusts: ConditionFeatures(levels: levels[.windGusts], at: hour),
                precipitation: PrecipitationFeatures(levels: levels[.precipitation], at: hour)
            )
        }
    }
}
