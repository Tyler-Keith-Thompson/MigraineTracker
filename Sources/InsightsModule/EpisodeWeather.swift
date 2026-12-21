import Foundation

/// The weather around one episode an early look looks at: the pressure at its logged hour, how the
/// pressure, the temperature and the humidity changed around it, and where the pressure went in the
/// day after it.
///
/// The time a person logs is only roughly when the pain began (it can start hours later), so the
/// hours after the logged one count as well as those before.
public struct EpisodeWeather: Hashable, Sendable {
    /// The hours after the logged one a change around it may end in: 8.
    public static let hoursAfter = 8

    /// When the episode was logged as starting.
    public let start: Date
    /// The weather's pressure at its logged hour, in hectopascals.
    public let pressure: Double
    /// Each part of the weather's largest change over its span to any hour from the logged one
    /// through ``hoursAfter`` after, the pressure first, then the temperature, then the humidity; a
    /// change the history doesn't hold left out.
    public let around: [QuantityChange]
    /// Where the pressure went in the 24 hours after, or `nil` before the history reaches any.
    public let low: LowAhead?

    /// The weather as given.
    ///
    /// - Parameters:
    ///   - start: When the episode was logged as starting.
    ///   - pressure: The weather's pressure at its logged hour, in hectopascals.
    ///   - around: The largest change of each part of the weather around the logged hour.
    ///   - low: Where the pressure went in the 24 hours after.
    public init(start: Date, pressure: Double, around: [QuantityChange], low: LowAhead?) {
        self.start = start
        self.pressure = pressure
        self.around = around
        self.low = low
    }

    // One a card, so the card stays a few lines: the rarest is what sets the episode apart, and a
    // tie goes to the larger change for its quantity, the one a person would have felt.
    /// The change that ordinary days at the same hour matched least often, of those they matched
    /// under a quarter of the time (the larger for its quantity on a tie, the earlier on a tie of
    /// both); `nil` when none was rare.
    public var rarest: QuantityChange? {
        let rare = around.filter { !$0.isSteady && $0.isRare }
        return rare.min { first, second in
            let firstProportion = first.rate?.proportion ?? 1
            let secondProportion = second.rate?.proportion ?? 1
            guard firstProportion == secondProportion else { return firstProportion < secondProportion }
            return first.relativeSize > second.relativeSize
        }
    }
}

extension QuantityChange {
    /// The change's size in steps of its quantity's smallest notable change.
    fileprivate var relativeSize: Double {
        abs(change) / quantity.smallestNotableChange
    }
}
