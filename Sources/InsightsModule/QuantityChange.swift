/// How one part of the weather changed around an episode's logged hour: the largest change over its
/// ``WeatherQuantity/span`` to any hour from the logged one through ``EpisodeWeather/hoursAfter``
/// after, and how often the person's ordinary days changed at least as much the same way over the
/// same hours from the same clock hour.
public struct QuantityChange: Hashable, Sendable {
    /// The part of the weather.
    public let quantity: WeatherQuantity
    /// The change, signed, in the quantity's unit.
    public let change: Double
    /// Of the ordinary days with an answer at the same clock hour, those whose largest change the
    /// same way over the same hours was at least as large; `nil` when the change is steady or fewer
    /// than a week of days say.
    public let rate: BaseRate?

    /// A change as given.
    ///
    /// - Parameters:
    ///   - quantity: The part of the weather.
    ///   - change: The change, signed, in the quantity's unit.
    ///   - rate: How often ordinary days at the same hour changed at least as much the same way.
    public init(quantity: WeatherQuantity, change: Double, rate: BaseRate?) {
        self.quantity = quantity
        self.change = change
        self.rate = rate
    }

    /// The hours it changed over: its quantity's ``WeatherQuantity/span``.
    public var hours: Int {
        quantity.span
    }

    /// Whether the change is under the quantity's ``WeatherQuantity/smallestNotableChange``.
    public var isSteady: Bool {
        abs(change) < quantity.smallestNotableChange
    }

    /// Whether ordinary days at the same hour changed as much under a quarter of the time.
    public var isRare: Bool {
        rate.map { $0.proportion < OrdinaryHours.rareRate } ?? false
    }
}
