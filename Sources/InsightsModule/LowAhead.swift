/// Where the weather's pressure went in the 24 hours after an hour: how far it fell, for how long,
/// and how low it bottomed out against the week around it and the person's own pressures.
public struct LowAhead: Hashable, Sendable {
    /// The hours after the starting hour the low is read over: 24.
    public static let hours = 24

    /// The pressure at the starting hour, in hectopascals.
    public let startLevel: Double
    /// The lowest pressure from the starting hour through the hours known after it, in hectopascals.
    public let lowLevel: Double
    /// The hours after the starting hour the low first came; 0 when nothing after it was lower.
    public let hoursToLow: Int
    /// Of the ``hours`` after, how many the history reaches.
    public let hoursKnown: Int
    /// Whether the pressure rose above the low at an hour after it the history holds.
    public let roseAfter: Bool
    /// Whether nothing in the history within three and a half days either side of the low was lower.
    public let isLowestOfWeek: Bool
    /// Whether the low was at or below the person's tenth percentile of the weather's pressure.
    public let isBelowTenthPercentile: Bool

    /// A low as given.
    ///
    /// - Parameters:
    ///   - startLevel: The pressure at the starting hour, in hectopascals.
    ///   - lowLevel: The lowest pressure from then through the hours known, in hectopascals.
    ///   - hoursToLow: The hours after the starting hour the low first came.
    ///   - hoursKnown: Of the 24 hours after, how many the history reaches.
    ///   - roseAfter: Whether the pressure rose above the low at an hour after it.
    ///   - isLowestOfWeek: Whether nothing within three and a half days of the low was lower.
    ///   - isBelowTenthPercentile: Whether the low was at or below the person's tenth percentile.
    public init(
        startLevel: Double,
        lowLevel: Double,
        hoursToLow: Int,
        hoursKnown: Int,
        roseAfter: Bool,
        isLowestOfWeek: Bool,
        isBelowTenthPercentile: Bool
    ) {
        self.startLevel = startLevel
        self.lowLevel = lowLevel
        self.hoursToLow = hoursToLow
        self.hoursKnown = hoursKnown
        self.roseAfter = roseAfter
        self.isLowestOfWeek = isLowestOfWeek
        self.isBelowTenthPercentile = isBelowTenthPercentile
    }

    /// How far the pressure fell to the low, in hectopascals.
    public var fall: Double {
        startLevel - lowLevel
    }

    /// Whether the pressure kept falling after the starting hour: to a low after it, by more than a
    /// steady pressure moves.
    public var keptFalling: Bool {
        fall >= WeatherQuantity.pressure.steadyBelow
    }

    /// Whether the pressure fell to the low by its smallest notable change or more, 1 hPa: further
    /// than the twice-daily tide dips.
    public var isNotable: Bool {
        fall >= WeatherQuantity.pressure.smallestNotableChange
    }

    /// Whether the history reaches all ``hours`` after the starting hour.
    public var isComplete: Bool {
        hoursKnown >= Self.hours
    }

    /// Whether the low is settled: the history reaches all ``hours`` after the starting hour and the
    /// pressure rose after the low, so it isn't still falling.
    public var isSettled: Bool {
        isComplete && roseAfter
    }
}
