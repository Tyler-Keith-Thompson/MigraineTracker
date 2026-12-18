extension TrainingExample {
    // The series stay apart (charter D1): whether this person's migraines follow the weather's fronts
    // or the changes where they are, altitude included, is for the model to learn from their data.
    /// The features of one hour: the weather source's pressure and its other conditions, the air
    /// quality source's air, and the barometer's pressure when it recorded at the hour.
    public struct Features: Hashable, Sendable {
        /// The weather source's sea-level pressure features.
        public let weather: SeriesFeatures
        /// The barometer's pressure features, or `nil` when it recorded no reading in the five minutes
        /// up to the hour, as it doesn't while the app is closed.
        public let barometer: SeriesFeatures?
        /// The weather source's other conditions at the hour, each missing when it has no value then.
        public let conditions: WeatherConditionsFeatures
        /// The air quality source's air at the hour, each value missing when it has none then.
        public let airQuality: AirQualityFeatures

        /// The features of both series, the weather's conditions and the air.
        ///
        /// - Parameters:
        ///   - weather: The weather source's pressure features.
        ///   - barometer: The barometer's features, or `nil` when it has no pressure at the hour.
        ///   - conditions: The weather source's other conditions; every one missing unless given.
        ///   - airQuality: The air quality source's air; every value missing unless given.
        public init(
            weather: SeriesFeatures,
            barometer: SeriesFeatures?,
            conditions: WeatherConditionsFeatures = WeatherConditionsFeatures(),
            airQuality: AirQualityFeatures = AirQualityFeatures()
        ) {
            self.weather = weather
            self.barometer = barometer
            self.conditions = conditions
            self.airQuality = airQuality
        }
    }
}
