extension TrainingExample {
    /// One weather condition's value at an hour and how it changed over the hours before, in the
    /// condition's unit.
    ///
    /// Each change is the value at the hour less the value that many hours earlier, so it is negative
    /// when the value fell, and `nil` when the weather source has no value at the earlier hour.
    public struct ConditionFeatures: Hashable, Sendable {
        /// The value at the hour.
        public let level: Double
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
        ///   - level: The value at the hour.
        ///   - threeHourChange: The change over the last 3 hours, or `nil`.
        ///   - sixHourChange: The change over the last 6 hours, or `nil`.
        ///   - twelveHourChange: The change over the last 12 hours, or `nil`.
        ///   - twentyFourHourChange: The change over the last 24 hours, or `nil`.
        public init(
            level: Double,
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
        init?(levels: HourlyLevels, at hour: Int) {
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
