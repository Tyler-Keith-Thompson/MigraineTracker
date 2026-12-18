extension TrainingExample {
    // Levels too, unlike the weather's conditions: the air's level is what the literature ties to
    // headaches (fine particles and nitrogen dioxide on the day, pollen in its season), so a model
    // needs it, beside the day's change.
    /// The air quality source's air at an hour: each value's level and how it changed over the day
    /// before.
    ///
    /// A value is `nil` when the source has none for it at the hour: for hours kept before the app
    /// asked about the air, and for the pollen outside Europe, which the source doesn't model. Nothing
    /// missing is filled in.
    public struct AirQualityFeatures: Hashable, Sendable {
        /// Particulate matter under 2.5 micrometers, in micrograms per cubic meter.
        public let pm25: AirQualityValueFeatures?
        /// Particulate matter under 10 micrometers, in micrograms per cubic meter.
        public let pm10: AirQualityValueFeatures?
        /// The ozone, in micrograms per cubic meter.
        public let ozone: AirQualityValueFeatures?
        /// The nitrogen dioxide, in micrograms per cubic meter.
        public let nitrogenDioxide: AirQualityValueFeatures?
        /// The US Air Quality Index.
        public let usAirQualityIndex: AirQualityValueFeatures?
        /// The alder pollen, in grains per cubic meter.
        public let alderPollen: AirQualityValueFeatures?
        /// The birch pollen, in grains per cubic meter.
        public let birchPollen: AirQualityValueFeatures?
        /// The grass pollen, in grains per cubic meter.
        public let grassPollen: AirQualityValueFeatures?
        /// The mugwort pollen, in grains per cubic meter.
        public let mugwortPollen: AirQualityValueFeatures?
        /// The olive pollen, in grains per cubic meter.
        public let olivePollen: AirQualityValueFeatures?
        /// The ragweed pollen, in grains per cubic meter.
        public let ragweedPollen: AirQualityValueFeatures?

        /// The air quality's features, as given, each `nil` unless given.
        ///
        /// - Parameters:
        ///   - pm25: The PM2.5's features, in micrograms per cubic meter.
        ///   - pm10: The PM10's features, in micrograms per cubic meter.
        ///   - ozone: The ozone's features, in micrograms per cubic meter.
        ///   - nitrogenDioxide: The nitrogen dioxide's features, in micrograms per cubic meter.
        ///   - usAirQualityIndex: The US Air Quality Index's features.
        ///   - alderPollen: The alder pollen's features, in grains per cubic meter.
        ///   - birchPollen: The birch pollen's features, in grains per cubic meter.
        ///   - grassPollen: The grass pollen's features, in grains per cubic meter.
        ///   - mugwortPollen: The mugwort pollen's features, in grains per cubic meter.
        ///   - olivePollen: The olive pollen's features, in grains per cubic meter.
        ///   - ragweedPollen: The ragweed pollen's features, in grains per cubic meter.
        public init(
            pm25: AirQualityValueFeatures? = nil,
            pm10: AirQualityValueFeatures? = nil,
            ozone: AirQualityValueFeatures? = nil,
            nitrogenDioxide: AirQualityValueFeatures? = nil,
            usAirQualityIndex: AirQualityValueFeatures? = nil,
            alderPollen: AirQualityValueFeatures? = nil,
            birchPollen: AirQualityValueFeatures? = nil,
            grassPollen: AirQualityValueFeatures? = nil,
            mugwortPollen: AirQualityValueFeatures? = nil,
            olivePollen: AirQualityValueFeatures? = nil,
            ragweedPollen: AirQualityValueFeatures? = nil
        ) {
            self.pm25 = pm25
            self.pm10 = pm10
            self.ozone = ozone
            self.nitrogenDioxide = nitrogenDioxide
            self.usAirQualityIndex = usAirQualityIndex
            self.alderPollen = alderPollen
            self.birchPollen = birchPollen
            self.grassPollen = grassPollen
            self.mugwortPollen = mugwortPollen
            self.olivePollen = olivePollen
            self.ragweedPollen = ragweedPollen
        }

        /// The features `levels` gives at `hour`.
        init(levels: AirQualityLevels, at hour: Int) {
            self.init(
                pm25: AirQualityValueFeatures(levels: levels[.pm25], at: hour),
                pm10: AirQualityValueFeatures(levels: levels[.pm10], at: hour),
                ozone: AirQualityValueFeatures(levels: levels[.ozone], at: hour),
                nitrogenDioxide: AirQualityValueFeatures(levels: levels[.nitrogenDioxide], at: hour),
                usAirQualityIndex: AirQualityValueFeatures(levels: levels[.usAirQualityIndex], at: hour),
                alderPollen: AirQualityValueFeatures(levels: levels[.alderPollen], at: hour),
                birchPollen: AirQualityValueFeatures(levels: levels[.birchPollen], at: hour),
                grassPollen: AirQualityValueFeatures(levels: levels[.grassPollen], at: hour),
                mugwortPollen: AirQualityValueFeatures(levels: levels[.mugwortPollen], at: hour),
                olivePollen: AirQualityValueFeatures(levels: levels[.olivePollen], at: hour),
                ragweedPollen: AirQualityValueFeatures(levels: levels[.ragweedPollen], at: hour)
            )
        }
    }

    /// One air quality value at an hour and how it changed over the day before, in the value's unit.
    public struct AirQualityValueFeatures: Hashable, Sendable {
        /// The value at the hour.
        public let level: Double
        /// The value at the hour less the value 24 hours earlier, so negative when it fell, or `nil`
        /// when the source has no value then.
        public let twentyFourHourChange: Double?

        /// One value's features, as given.
        ///
        /// - Parameters:
        ///   - level: The value at the hour.
        ///   - twentyFourHourChange: The change over the last 24 hours, or `nil`.
        public init(level: Double, twentyFourHourChange: Double?) {
            self.level = level
            self.twentyFourHourChange = twentyFourHourChange
        }

        /// The features of the value `levels` holds at `hour`, or `nil` when it has none then.
        init?(levels: HourlyLevels, at hour: Int) {
            guard let level = levels[hour] else {
                return nil
            }
            self.init(level: level, twentyFourHourChange: levels[hour - 24].map { level - $0 })
        }
    }
}
