/// An event that came before a kind's episodes more often than before the same hours in other
/// weeks, by more than chance explains once every event checked is counted.
public struct Pattern: Hashable, Sendable {
    /// The event.
    public let exposure: Exposure
    /// The episodes it came before.
    public let exposedEpisodes: Int
    /// The episodes with an answer for it, and a pair of control hours with one at both.
    public let episodesWithData: Int
    /// The control hours it came before, over every episode with data.
    public let exposedControls: Int
    /// The control hours with an answer for it, over every episode with data.
    public let controlsWithData: Int
    /// How much more often it came before episodes than before their controls.
    public let oddsRatio: ConditionalOddsRatio
    /// How sure the pattern is.
    public let certainty: Certainty

    /// The pattern `exposure` makes over `sets`, its matched sets.
    init(exposure: Exposure, sets: [MatchedSet], oddsRatio: ConditionalOddsRatio) {
        self.exposure = exposure
        exposedEpisodes = sets.filter(\.caseExposed).count
        episodesWithData = sets.count
        exposedControls = sets.reduce(0) { $0 + $1.exposedControls }
        controlsWithData = sets.reduce(0) { $0 + $1.controls }
        self.oddsRatio = oddsRatio
        certainty = Certainty(episodes: sets.count, oddsRatio: oddsRatio)
    }
}
