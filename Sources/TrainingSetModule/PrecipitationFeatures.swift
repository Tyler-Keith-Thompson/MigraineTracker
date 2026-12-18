extension TrainingExample {
    // Totals rather than changes: each hour's value is already the water that fell over an hour, so
    // the change between two hours says little (an hour of rain after a dry one and a dry hour after
    // rain differ only in sign), while how much fell over the day before is what a wet spell is.
    /// The rain, showers and snow, as water, that fell in the hours up to an hour, in millimeters.
    ///
    /// Each total is the sum of the hour's value and those of the hours just before it, each hour's
    /// value being the water that fell in the hour before it, so the 3-hour total covers the three
    /// hours up to the hour. A total is `nil` when the weather source has no value for one of its
    /// hours: nothing missing is taken for dry.
    public struct PrecipitationFeatures: Hashable, Sendable {
        /// The water that fell in the hour up to the hour, in millimeters.
        public let lastHour: Double
        /// The water that fell in the 3 hours up to the hour, in millimeters, or `nil`.
        public let threeHourTotal: Double?
        /// The water that fell in the 6 hours up to the hour, in millimeters, or `nil`.
        public let sixHourTotal: Double?
        /// The water that fell in the 12 hours up to the hour, in millimeters, or `nil`.
        public let twelveHourTotal: Double?
        /// The water that fell in the 24 hours up to the hour, in millimeters, or `nil`.
        public let twentyFourHourTotal: Double?

        /// The precipitation features, as given.
        ///
        /// - Parameters:
        ///   - lastHour: The water that fell in the hour up to the hour, in millimeters.
        ///   - threeHourTotal: The water that fell in the 3 hours up to the hour, or `nil`.
        ///   - sixHourTotal: The water that fell in the 6 hours up to the hour, or `nil`.
        ///   - twelveHourTotal: The water that fell in the 12 hours up to the hour, or `nil`.
        ///   - twentyFourHourTotal: The water that fell in the 24 hours up to the hour, or `nil`.
        public init(
            lastHour: Double,
            threeHourTotal: Double?,
            sixHourTotal: Double?,
            twelveHourTotal: Double?,
            twentyFourHourTotal: Double?
        ) {
            self.lastHour = lastHour
            self.threeHourTotal = threeHourTotal
            self.sixHourTotal = sixHourTotal
            self.twelveHourTotal = twelveHourTotal
            self.twentyFourHourTotal = twentyFourHourTotal
        }

        /// The precipitation features `levels` gives at `hour`, or `nil` when it has no value then.
        ///
        /// - Complexity: O(1): at most 24 hours are summed.
        init?(levels: HourlyLevels, at hour: Int) {
            guard let lastHour = levels[hour] else {
                return nil
            }
            self.init(
                lastHour: lastHour,
                threeHourTotal: levels.total(over: 3, upTo: hour),
                sixHourTotal: levels.total(over: 6, upTo: hour),
                twelveHourTotal: levels.total(over: 12, upTo: hour),
                twentyFourHourTotal: levels.total(over: 24, upTo: hour)
            )
        }
    }
}

extension HourlyLevels {
    /// The sum of the values of the `hours` hours up to and including `hour`, from `hour` back, or
    /// `nil` when one of them has none.
    fileprivate func total(over hours: Int, upTo hour: Int) -> Double? {
        (0 ..< hours).reduce(Optional(0.0)) { total, back in
            total.flatMap { total in self[hour - back].map { total + $0 } }
        }
    }
}
