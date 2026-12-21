/// A ``WeatherChange`` that came around most of the episodes an early look looks at, by its
/// quantity's smallest notable change or more over its span, and how often the person's ordinary days
/// at the same hours did as much.
public struct SharedChange: Hashable, Sendable {
    /// The share of ordinary days from which a change is common: half.
    public static let commonRate = 0.5

    /// The change.
    public let change: WeatherChange
    /// How many of the episodes it came around.
    public let episodes: Int
    /// Its typical largest measure around them, the median, signed, in its quantity's unit.
    public let typicalSize: Double
    /// Of the ordinary days at the same hours, pooled over the episodes, those that changed at
    /// least the typical size the same way; `nil` when fewer than a week of days say.
    public let rate: BaseRate?

    /// A change as given.
    ///
    /// - Parameters:
    ///   - change: The change.
    ///   - episodes: How many of the episodes it came around.
    ///   - typicalSize: Its median largest measure around them.
    ///   - rate: How often ordinary days at the same hours changed as much.
    public init(change: WeatherChange, episodes: Int, typicalSize: Double, rate: BaseRate?) {
        self.change = change
        self.episodes = episodes
        self.typicalSize = typicalSize
        self.rate = rate
    }

    /// The hours it is read over: its quantity's ``WeatherQuantity/span``.
    public var hours: Int {
        change.quantity.span
    }

    /// Whether ordinary days at the same hours changed as much under a quarter of the time.
    public var isRare: Bool {
        rate.map { $0.proportion < OrdinaryHours.rareRate } ?? false
    }

    /// Whether ordinary days at the same hours changed as much half the time or more, so the change
    /// alone says little.
    public var isCommon: Bool {
        rate.map { $0.proportion >= Self.commonRate } ?? false
    }
}
