import Foundation

extension PressureTendency {
    /// Whether the pressure is rising, steady or falling over the last three hours.
    public enum Trend: CaseIterable, Hashable, Sendable {
        /// Up by a hectopascal or more.
        case rising
        /// Within a hectopascal of where it was.
        case steady
        /// Down by a hectopascal or more, but less than two.
        case falling
        /// Down by two hectopascals or more.
        case fallingFast
        /// The readings can't tell: there is no reading from about three hours ago, or none from
        /// the last half hour.
        case unknown

        // The WMO's pressure tendency is the change over three hours, so the trend is read from that
        // one. The bands are the app's own, coarser than the forecast terms (the Met Office's
        // "slowly" covers 0.1 to 1.5 hPa in three hours), so that a phone barometer's drift and the
        // pressure's daily swing don't read as a trend: steady within 1 hPa either way, and falling
        // fast from 2 hPa, about 0.06 inHg, the fall the US National Weather Service's observers
        // note as "falling rapidly" when it comes within an hour.
        /// The least change over three hours that is a rise or a fall rather than steady: a hectopascal.
        package static let smallestMove = Measurement(value: 1.0, unit: UnitPressure.hectopascals)
        /// The least fall over three hours that is a fast one, without its sign: two hectopascals.
        package static let fastFall = Measurement(value: 2.0, unit: UnitPressure.hectopascals)

        /// The trend a three-hour change of `hectopascals` makes, or ``unknown`` when it is `nil`.
        ///
        /// - Parameter hectopascals: The change over three hours, in hectopascals: negative when the
        ///   pressure fell, or `nil` when the readings can't tell.
        public init(threeHourChange hectopascals: Double?) {
            guard let change = hectopascals else {
                self = .unknown
                return
            }
            switch change {
            case ...(-Self.fastFall.value): self = .fallingFast
            case ...(-Self.smallestMove.value): self = .falling
            case Self.smallestMove.value...: self = .rising
            default: self = .steady
            }
        }
    }
}
