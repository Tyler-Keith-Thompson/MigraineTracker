/// The weather around the episodes an early look looks at: one ``EpisodeWeather`` each, latest
/// first, and the ``WeatherSummary`` of what they had in common.
public struct WeatherAround: Hashable, Sendable {
    /// The weather around each episode, latest first.
    public let episodes: [EpisodeWeather]
    /// What they had in common.
    public let summary: WeatherSummary

    /// The weather as given.
    ///
    /// - Parameters:
    ///   - episodes: The weather around each episode, latest first.
    ///   - summary: What they had in common.
    public init(episodes: [EpisodeWeather], summary: WeatherSummary) {
        self.episodes = episodes
        self.summary = summary
    }
}
