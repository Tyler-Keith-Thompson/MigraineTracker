// A protocol rather than a second copy of each feature's initializer: an hour of the forecast reads
// its features from the history and the forecast together (AheadLevels) the way an hour of the
// history reads them from the history alone (HourlyLevels).
/// One series' value at each whole hour it has one for, by whole hours of UTC since 1970.
protocol HourlyValues {
    /// The value at `hour`, or `nil` when the series has none then.
    subscript(hour: Int) -> Double? { get }

    /// The value at `hour` less the value `hours` hours before it, or `nil` when the series doesn't
    /// give that change.
    func change(at hour: Int, since hours: Int) -> Double?
}

extension HourlyLevels: HourlyValues {}

extension AheadLevels: HourlyValues {
    // Never cut by device or place: only the weather's series reads ahead, and its sea-level
    // pressure is corrected for height.
    /// The value at `hour` less the value `hours` hours before it, each from the history where it
    /// holds the hour and from the forecast where it doesn't; `nil` when either is missing.
    func change(at hour: Int, since hours: Int) -> Double? {
        guard let now = self[hour], let then = self[hour - hours] else {
            return nil
        }
        return now - then
    }
}
