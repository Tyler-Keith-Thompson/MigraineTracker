/// What one side of an episode's card says, before it or after it: one line for each part of the
/// weather that did something unusual, and the rest in a word each.
public struct WeatherSide<Line: Hashable & Sendable>: Hashable, Sendable {
    /// The line of each part of the weather that did something unusual at the episode's hour, the
    /// pressure first, then the temperature, then the humidity, then, after it, all three together.
    public let unusual: [Line]
    /// The parts that changed, but as much as on the person's ordinary days at the same hour.
    public let ordinary: [WeatherQuantity]
    /// The parts that held steady.
    public let steady: [WeatherQuantity]

    /// A side of the card.
    ///
    /// - Parameters:
    ///   - unusual: The line of each part that did something unusual.
    ///   - ordinary: The parts that changed as on ordinary days.
    ///   - steady: The parts that held steady.
    public init(unusual: [Line], ordinary: [WeatherQuantity], steady: [WeatherQuantity]) {
        self.unusual = unusual
        self.ordinary = ordinary
        self.steady = steady
    }
}
