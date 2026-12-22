extension TrainingExample {
    // The model reads the changes alone, not the value at the hour (FeatureVector): a temperature or
    // a humidity mostly says what season and place it is, which a model fitted to a few migraines
    // would take for a cause, while how fast the weather turns is what can plausibly set a migraine
    // off. Rejected: fitting the values, with which a model of a few migraines called many hours of
    // weather unrelated to them high. The value is kept beside them all the same, for a rule the
    // person writes themselves (Insights' hunches: "the temperature at or below 5 °C").
    /// How one weather condition stood at an hour and changed over the hours before it, in the
    /// condition's unit.
    ///
    /// Each change is the value at the hour less the value that many hours earlier, so it is negative
    /// when the value fell, and `nil` when the weather source has no value at the earlier hour.
    public struct ConditionFeatures: Hashable, Sendable {
        /// The value at the hour; a training set always gives it, and only features made by hand go
        /// without.
        public let level: Double?
        /// The change over the last 3 hours, or `nil` when it isn't known.
        public let threeHourChange: Double?
        /// The change over the last 6 hours, or `nil` when it isn't known.
        public let sixHourChange: Double?
        /// The change over the last 12 hours, or `nil` when it isn't known.
        public let twelveHourChange: Double?
        /// The change over the last 24 hours, or `nil` when it isn't known.
        public let twentyFourHourChange: Double?

        /// One condition's features, as given.
        ///
        /// - Parameters:
        ///   - level: The value at the hour, or `nil`; `nil` unless given.
        ///   - threeHourChange: The change over the last 3 hours, or `nil`.
        ///   - sixHourChange: The change over the last 6 hours, or `nil`.
        ///   - twelveHourChange: The change over the last 12 hours, or `nil`.
        ///   - twentyFourHourChange: The change over the last 24 hours, or `nil`.
        public init(
            level: Double? = nil,
            threeHourChange: Double?,
            sixHourChange: Double?,
            twelveHourChange: Double?,
            twentyFourHourChange: Double?
        ) {
            self.level = level
            self.threeHourChange = threeHourChange
            self.sixHourChange = sixHourChange
            self.twelveHourChange = twelveHourChange
            self.twentyFourHourChange = twentyFourHourChange
        }

        /// The features of the condition `levels` holds at `hour`, or `nil` when it has no value then.
        init?(levels: some HourlyValues, at hour: Int) {
            guard let level = levels[hour] else {
                return nil
            }
            self.init(
                level: level,
                threeHourChange: levels[hour - 3].map { level - $0 },
                sixHourChange: levels[hour - 6].map { level - $0 },
                twelveHourChange: levels[hour - 12].map { level - $0 },
                twentyFourHourChange: levels[hour - 24].map { level - $0 }
            )
        }
    }
}
