/// The pressure kept falling after most of the episodes an early look looks at, to a settled low:
/// typically how long and how low, and how it stood against the week and the person's own lows.
public struct SharedLow: Hashable, Sendable {
    /// How many of the episodes the pressure kept falling after.
    public let episodes: Int
    /// The median hours it kept falling for, to the whole hour.
    public let typicalHours: Int
    /// The median low it reached, in hectopascals.
    public let typicalLevel: Double
    /// Of ``episodes``, how many lows were the lowest of the week around them.
    public let lowestOfWeek: Int
    /// Of ``episodes``, how many lows were at or below the person's tenth percentile.
    public let belowTenthPercentile: Int

    /// A low as given.
    ///
    /// - Parameters:
    ///   - episodes: How many of the episodes the pressure kept falling after.
    ///   - typicalHours: The median hours it kept falling for.
    ///   - typicalLevel: The median low, in hectopascals.
    ///   - lowestOfWeek: How many lows were the lowest of their week.
    ///   - belowTenthPercentile: How many lows were at or below the person's tenth percentile.
    public init(episodes: Int, typicalHours: Int, typicalLevel: Double, lowestOfWeek: Int, belowTenthPercentile: Int) {
        self.episodes = episodes
        self.typicalHours = typicalHours
        self.typicalLevel = typicalLevel
        self.lowestOfWeek = lowestOfWeek
        self.belowTenthPercentile = belowTenthPercentile
    }
}
