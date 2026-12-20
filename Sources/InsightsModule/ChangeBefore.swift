/// How one part of the weather changed over some hours up to an episode's logged hour, and how often
/// the person's ordinary days changed at least as much the same way over the same hours to the same
/// clock hour.
public struct ChangeBefore: Hashable, Sendable {
    /// The hours a change before an episode is read over: 3, 6, 12 and 24.
    public static let spans = [3, 6, 12, 24]

    /// The part of the weather.
    public let quantity: WeatherQuantity
    /// The hours it changed over, up to the logged hour.
    public let hours: Int
    /// The change, signed, in the quantity's unit.
    public let change: Double
    /// Of the ordinary days with an answer at the same clock hour, those whose change over the same
    /// hours was at least as large the same way; `nil` when the change is steady or fewer than a
    /// week of days say.
    public let rate: BaseRate?

    /// A change as given.
    ///
    /// - Parameters:
    ///   - quantity: The part of the weather.
    ///   - hours: The hours it changed over.
    ///   - change: The change, signed, in the quantity's unit.
    ///   - rate: How often ordinary days at the same hour changed at least as much the same way.
    public init(quantity: WeatherQuantity, hours: Int, change: Double, rate: BaseRate?) {
        self.quantity = quantity
        self.hours = hours
        self.change = change
        self.rate = rate
    }

    /// Whether the change is under the quantity's ``WeatherQuantity/smallestNotableChange``.
    public var isSteady: Bool {
        abs(change) < quantity.smallestNotableChange
    }
}
