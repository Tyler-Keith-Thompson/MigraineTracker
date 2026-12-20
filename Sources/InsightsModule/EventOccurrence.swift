/// An ``HourMatchedEvent`` that came in some hours around an episode, and how often it came in the
/// same hours of the person's ordinary days.
public struct EventOccurrence: Hashable, Sendable {
    /// The event.
    public let event: HourMatchedEvent
    /// Its largest measure in those hours, signed, in its quantity's unit (the lowest pressure for
    /// the low); `nil` for the three together.
    public let size: Double?
    /// How often it came in the same hours from the same clock hour on ordinary days, or `nil` when
    /// fewer than a week of days say.
    public let rate: BaseRate?

    /// An occurrence as given.
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - size: Its largest measure in the hours, or `nil` for the three together.
    ///   - rate: How often it came in the same hours of ordinary days.
    public init(event: HourMatchedEvent, size: Double?, rate: BaseRate?) {
        self.event = event
        self.size = size
        self.rate = rate
    }
}
