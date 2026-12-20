import Foundation

/// The weather around one episode an early look looks at: the pressure at its logged hour, how the
/// pressure, the temperature and the humidity changed before it, what came in the hours after it,
/// and where the pressure went in the day after it.
///
/// The time a person logs is only roughly when the pain began (it can start hours later), so the
/// hours after the logged one count as well as those before.
public struct EpisodeWeather: Hashable, Sendable {
    /// The hours after the logged one an event may come in: 8.
    public static let hoursAfter = 8

    /// When the episode was logged as starting.
    public let start: Date
    /// The weather's pressure at its logged hour, in hectopascals.
    public let pressure: Double
    /// Each part of the weather's change over 3, 6, 12 and 24 hours up to the logged hour, pressure
    /// first, then temperature, then humidity, each shortest first; a change the history doesn't
    /// hold left out.
    public let before: [ChangeBefore]
    /// The events, but the low, that came in the ``hoursAfter`` hours after the logged one, in the
    /// order of `HourMatchedEvent.allCases`.
    public let after: [EventOccurrence]
    /// Of the ``hoursAfter`` hours after, how many the history reaches.
    public let hoursAfterKnown: Int
    /// Where the pressure went in the 24 hours after, or `nil` before the history reaches any.
    public let low: LowAhead?

    /// The weather as given.
    ///
    /// - Parameters:
    ///   - start: When the episode was logged as starting.
    ///   - pressure: The weather's pressure at its logged hour, in hectopascals.
    ///   - before: The changes up to the logged hour.
    ///   - after: The events in the hours after it.
    ///   - hoursAfterKnown: Of the 8 hours after, how many the history reaches.
    ///   - low: Where the pressure went in the 24 hours after.
    public init(start: Date, pressure: Double, before: [ChangeBefore], after: [EventOccurrence], hoursAfterKnown: Int, low: LowAhead?) {
        self.start = start
        self.pressure = pressure
        self.before = before
        self.after = after
        self.hoursAfterKnown = hoursAfterKnown
        self.low = low
    }
}
