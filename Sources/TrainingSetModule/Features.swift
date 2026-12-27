extension TrainingExample {
    // The series stay apart (charter D1): whether this person's migraines follow the weather's fronts
    // or the changes where they are, altitude included, is for the model to learn from their data.
    /// The features of one hour: the weather source's pressure and its other conditions, how its
    /// weather goes on after the hour, the air
    /// quality source's air, the barometer's pressure when it recorded at the hour, and the context
    /// beyond the weather: the time of day and week, the daylight, the person's travel, how busy
    /// their calendar is, what the Health data they share says, how much their watch moved, and what
    /// they had logged.
    public struct Features: Hashable, Sendable {
        /// The weather source's sea-level pressure features.
        public let weather: SeriesFeatures
        /// The barometer's pressure features, or `nil` when it recorded no reading in the five minutes
        /// up to the hour, as it doesn't while the app is closed.
        public let barometer: SeriesFeatures?
        /// The weather source's other conditions at the hour, each missing when it has no value then.
        public let conditions: WeatherConditionsFeatures
        /// How the weather source's pressure, temperature and humidity go on after the hour: what
        /// the history holds after it, or the forecast for the hours it doesn't hold yet.
        public let forecast: ForecastFeatures
        /// The air quality source's air at the hour, each value missing when it has none then.
        public let airQuality: AirQualityFeatures
        /// Where the hour falls in the person's day and week; a training set always gives it, and
        /// only features made by hand go without.
        public let time: TimeFeatures?
        /// The daylight where the person was, or `nil` when the history holds no location for the
        /// hour.
        public let daylight: DaylightFeatures?
        /// How far the person travelled before the hour.
        public let travel: TravelFeatures
        /// How busy the person's calendar is on the hour's day and the next, each missing unless
        /// they let the app read it.
        public let schedule: ScheduleFeatures
        /// What the Health data the person shares says before the hour, each missing unless they
        /// let the app read it and Health holds it.
        public let health: HealthFeatures
        /// How much the person's watch moved before the hour, each missing unless they wore it.
        public let movement: MovementFeatures
        /// What the person had logged before the hour, each missing without a log.
        public internal(set) var log: LogFeatures

        /// The features of both series, the weather's conditions and the hours after, the air, the
        /// context, Health, the watch's movement and the log.
        ///
        /// - Parameters:
        ///   - weather: The weather source's pressure features.
        ///   - barometer: The barometer's features, or `nil` when it has no pressure at the hour.
        ///   - conditions: The weather source's other conditions; every one missing unless given.
        ///   - forecast: How the weather goes on after the hour; every one missing unless given.
        ///   - airQuality: The air quality source's air; every value missing unless given.
        ///   - time: Where the hour falls in the day and week, or `nil`, unless given.
        ///   - daylight: The daylight, or `nil`, unless given.
        ///   - travel: The travel; every feature missing unless given.
        ///   - schedule: The calendar's load; both days missing unless given.
        ///   - health: What Health says; every feature missing unless given.
        ///   - movement: The watch's movement; every feature missing unless given.
        ///   - log: What the person had logged; every feature missing unless given.
        public init(
            weather: SeriesFeatures,
            barometer: SeriesFeatures?,
            conditions: WeatherConditionsFeatures = WeatherConditionsFeatures(),
            forecast: ForecastFeatures = ForecastFeatures(),
            airQuality: AirQualityFeatures = AirQualityFeatures(),
            time: TimeFeatures? = nil,
            daylight: DaylightFeatures? = nil,
            travel: TravelFeatures = TravelFeatures(),
            schedule: ScheduleFeatures = ScheduleFeatures(),
            health: HealthFeatures = HealthFeatures(),
            movement: MovementFeatures = MovementFeatures(),
            log: LogFeatures = LogFeatures()
        ) {
            self.weather = weather
            self.barometer = barometer
            self.conditions = conditions
            self.forecast = forecast
            self.airQuality = airQuality
            self.time = time
            self.daylight = daylight
            self.travel = travel
            self.schedule = schedule
            self.health = health
            self.movement = movement
            self.log = log
        }
    }
}
