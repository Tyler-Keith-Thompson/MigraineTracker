import Foundation

/// The ordinary day nearest the episodes an early look looks at that brought some of what they
/// shared, with no episode within a day: what it matched and what it didn't.
public struct NearMiss: Hashable, Sendable {
    /// The hour the matching hours begin at on that day.
    public let hour: Date
    /// The shared changes it brought as far as around one of the episodes, in the order of
    /// `WeatherChange.allCases`.
    public let matched: [WeatherChange]
    /// The shared changes it didn't, in the same order.
    public let missed: [WeatherChange]
    /// Whether the pressure fell as low as after the episodes, or `nil` when they shared no low.
    public let matchedLow: Bool?
    /// Where the pressure went in the 24 hours after ``hour``, or `nil` when the history doesn't say.
    public let low: LowAhead?
    /// Whether the pressure fell more than a steady pressure moves over the 12 hours to ``hour``.
    public let fellBefore: Bool

    /// A near miss as given.
    ///
    /// - Parameters:
    ///   - hour: The hour the matching hours begin at.
    ///   - matched: The shared changes it brought.
    ///   - missed: The shared changes it didn't.
    ///   - matchedLow: Whether the pressure fell as low, or `nil` with no shared low.
    ///   - low: Where the pressure went in the 24 hours after.
    ///   - fellBefore: Whether the pressure fell over the 12 hours to `hour`.
    public init(hour: Date, matched: [WeatherChange], missed: [WeatherChange], matchedLow: Bool?, low: LowAhead?, fellBefore: Bool) {
        self.hour = hour
        self.matched = matched
        self.missed = missed
        self.matchedLow = matchedLow
        self.low = low
        self.fellBefore = fellBefore
    }
}
