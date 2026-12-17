extension TrainingExample {
    // The series stay apart (charter D1): whether this person's migraines follow the weather's fronts
    // or the changes where they are, altitude included, is for the model to learn from their data.
    /// The pressure features of one hour: the weather source's, and the barometer's when it recorded
    /// at the hour.
    public struct Features: Hashable, Sendable {
        /// The weather source's sea-level pressure features.
        public let weather: SeriesFeatures
        /// The barometer's pressure features, or `nil` when it recorded no reading in the five minutes
        /// up to the hour, as it doesn't while the app is closed.
        public let barometer: SeriesFeatures?

        /// The features of both series.
        ///
        /// - Parameters:
        ///   - weather: The weather source's features.
        ///   - barometer: The barometer's features, or `nil` when it has no pressure at the hour.
        public init(weather: SeriesFeatures, barometer: SeriesFeatures?) {
            self.weather = weather
            self.barometer = barometer
        }
    }
}
