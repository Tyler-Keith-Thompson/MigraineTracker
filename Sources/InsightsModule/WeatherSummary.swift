/// What the episodes an early look looks at had in common, as facts for a few sentences to say: each
/// change that came around most of them and is unusual for those hours, where the pressure bottomed
/// out after them, and the nearest ordinary day that matched in part.
public struct WeatherSummary: Hashable, Sendable {
    /// How many episodes the look looks at.
    public let episodes: Int
    /// The changes they shared, in the order of `HourMatchedEvent.allCases`.
    public let changes: [SharedChange]
    /// The low the pressure kept falling to after most of them, or `nil` when it didn't or the low
    /// didn't stand out.
    public let low: SharedLow?
    /// The nearest ordinary day that brought some of what they shared but not all, or `nil` with
    /// fewer than two things shared or no such day.
    public let nearMiss: NearMiss?
    /// How many events the look checked: each ``Exposure`` and ``HourMatchedEvent`` with the ordinary
    /// days to say how rare it is.
    public let checked: Int

    /// A summary as given.
    ///
    /// - Parameters:
    ///   - episodes: How many episodes the look looks at.
    ///   - changes: The changes they shared.
    ///   - low: The low the pressure kept falling to after most of them.
    ///   - nearMiss: The nearest ordinary day that matched in part.
    ///   - checked: How many events the look checked.
    public init(episodes: Int, changes: [SharedChange], low: SharedLow?, nearMiss: NearMiss?, checked: Int) {
        self.episodes = episodes
        self.changes = changes
        self.low = low
        self.nearMiss = nearMiss
        self.checked = checked
    }

    /// Whether the episodes shared nothing unusual.
    public var isEmpty: Bool {
        changes.isEmpty && low == nil
    }
}
