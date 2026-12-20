/// An ``HourMatchedEvent`` that came around most of the episodes an early look looks at and is
/// unusual for those hours on the person's ordinary days.
public struct SharedChange: Hashable, Sendable {
    /// The event.
    public let event: HourMatchedEvent
    /// How many of the episodes it came around.
    public let episodes: Int
    /// Its typical largest measure around them, the median, signed, in its quantity's unit; `nil`
    /// for the three together.
    public let typicalSize: Double?
    /// How often it came in the same hours of ordinary days, pooled over the episodes.
    public let rate: BaseRate

    /// A change as given.
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - episodes: How many of the episodes it came around.
    ///   - typicalSize: Its median largest measure around them.
    ///   - rate: How often it came in the same hours of ordinary days.
    public init(event: HourMatchedEvent, episodes: Int, typicalSize: Double?, rate: BaseRate) {
        self.event = event
        self.episodes = episodes
        self.typicalSize = typicalSize
        self.rate = rate
    }
}
