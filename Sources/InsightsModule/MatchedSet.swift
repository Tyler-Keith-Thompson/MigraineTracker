/// One episode and its controls, as one event saw them: whether the event came before the episode,
/// and before how many of the control hours compared with it.
struct MatchedSet: Hashable, Sendable {
    /// Whether the event came before the episode.
    let caseExposed: Bool
    /// The control hours with an answer for the event.
    let controls: Int
    /// Of ``controls``, the ones the event came before.
    let exposedControls: Int

    /// How many of the set's members, the episode and its controls, the event came before.
    var exposed: Int {
        exposedControls + (caseExposed ? 1 : 0)
    }

    /// The set's members: the episode and its controls.
    var size: Int {
        controls + 1
    }

    /// Whether the set says anything about the event: under every odds ratio a set whose members
    /// were all exposed, or none were, has its episode exposed or not for certain.
    var isInformative: Bool {
        exposed > 0 && exposed < size
    }

    /// The chance the episode is the exposed one of the set, given how many were, when the odds of
    /// an episode after the event are `oddsRatio` times the odds without it.
    func caseExposureProbability(oddsRatio: Double) -> Double {
        let exposed = Double(exposed)
        return oddsRatio * exposed / (oddsRatio * exposed + Double(size) - exposed)
    }
}
