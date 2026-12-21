import Foundation

/// What the episodes an early look looks at had in common, as facts for a few sentences to say: each
/// notable change that came around most of them and how ordinary it is at those hours, whether all
/// three came within the same 6 hours, where the pressure bottomed out after them, and the nearest
/// ordinary day that matched in part.
public struct WeatherSummary: Hashable, Sendable {
    /// When the episodes the look looks at were logged as starting, latest first.
    public let starts: [Date]
    /// The changes they shared, in the order of `WeatherChange.allCases`.
    public let changes: [SharedChange]
    /// Around how many of them the pressure fell, the temperature dropped and the humidity rose
    /// within the same 6 hours, when that is most of them and all three are among ``changes``; else
    /// `nil`.
    public let together: Int?
    /// The low the pressure kept falling to after most of them, or `nil` when it didn't.
    public let low: SharedLow?
    /// The nearest ordinary day that brought some of what they shared but not all, or `nil` with
    /// fewer than two things shared or no such day.
    public let nearMiss: NearMiss?
    /// How many events the look checked: each ``Exposure`` and ``WeatherChange`` with the ordinary
    /// days to say how often it comes.
    public let checked: Int

    /// A summary as given.
    ///
    /// - Parameters:
    ///   - starts: When the episodes were logged as starting, latest first.
    ///   - changes: The changes they shared.
    ///   - together: Around how many all three came within the same 6 hours.
    ///   - low: The low the pressure kept falling to after most of them.
    ///   - nearMiss: The nearest ordinary day that matched in part.
    ///   - checked: How many events the look checked.
    public init(starts: [Date], changes: [SharedChange], together: Int?, low: SharedLow?, nearMiss: NearMiss?, checked: Int) {
        self.starts = starts
        self.changes = changes
        self.together = together
        self.low = low
        self.nearMiss = nearMiss
        self.checked = checked
    }

    /// How many episodes the look looks at.
    public var episodes: Int {
        starts.count
    }

    /// Whether the episodes shared nothing.
    public var isEmpty: Bool {
        changes.isEmpty && low == nil
    }
}
