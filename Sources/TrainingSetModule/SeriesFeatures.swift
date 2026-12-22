extension TrainingExample {
    /// One series' pressure at an hour and how it changed over the hours before, all in hectopascals.
    ///
    /// Each change is the pressure at the hour less the pressure that many hours earlier, so it is
    /// negative when the pressure fell, and `nil` when the series has no pressure at the earlier hour,
    /// or, for the barometer's, when the two pressures were taken on devices of different families
    /// (``/BarometerService/DeviceFamily``), which read two places.
    public struct SeriesFeatures: Hashable, Sendable {
        /// The pressure at the hour, in hectopascals.
        public let level: Double
        // The change over the last hour rather than the mean rate over the last three: that rate is
        // the three-hour change divided by three, which a linear model can't tell from it.
        /// How fast the pressure is changing, in hectopascals an hour: the change over the last hour,
        /// or `nil` when the series has no pressure an hour earlier.
        public let rateOfChange: Double?
        /// The change over the last 3 hours, in hectopascals, or `nil` when it isn't known.
        public let threeHourChange: Double?
        /// The change over the last 6 hours, in hectopascals, or `nil` when it isn't known.
        public let sixHourChange: Double?
        /// The change over the last 12 hours, in hectopascals, or `nil` when it isn't known.
        public let twelveHourChange: Double?
        /// The change over the last 24 hours, in hectopascals, or `nil` when it isn't known.
        public let twentyFourHourChange: Double?

        /// One series' features, as given.
        ///
        /// - Parameters:
        ///   - level: The pressure at the hour, in hectopascals.
        ///   - rateOfChange: The change over the last hour, in hectopascals, or `nil`.
        ///   - threeHourChange: The change over the last 3 hours, in hectopascals, or `nil`.
        ///   - sixHourChange: The change over the last 6 hours, in hectopascals, or `nil`.
        ///   - twelveHourChange: The change over the last 12 hours, in hectopascals, or `nil`.
        ///   - twentyFourHourChange: The change over the last 24 hours, in hectopascals, or `nil`.
        public init(
            level: Double,
            rateOfChange: Double?,
            threeHourChange: Double?,
            sixHourChange: Double?,
            twelveHourChange: Double?,
            twentyFourHourChange: Double?
        ) {
            self.level = level
            self.rateOfChange = rateOfChange
            self.threeHourChange = threeHourChange
            self.sixHourChange = sixHourChange
            self.twelveHourChange = twelveHourChange
            self.twentyFourHourChange = twentyFourHourChange
        }

        /// The features of the series `levels` holds at `hour`, or `nil` when it has no pressure then.
        init?(levels: some HourlyValues, at hour: Int) {
            guard let level = levels[hour] else {
                return nil
            }
            self.init(
                level: level,
                rateOfChange: levels.change(at: hour, since: 1),
                threeHourChange: levels.change(at: hour, since: 3),
                sixHourChange: levels.change(at: hour, since: 6),
                twelveHourChange: levels.change(at: hour, since: 12),
                twentyFourHourChange: levels.change(at: hour, since: 24)
            )
        }
    }
}
