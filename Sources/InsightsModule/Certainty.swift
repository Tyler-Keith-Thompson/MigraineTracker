// Words rather than a percentage: a person reads "Early sign" as it is meant, where a probability
// invites being read as the chance the event sets off the pain.
/// How sure a pattern is, in words, from how many episodes it rests on and where its interval's
/// lower end lies.
///
/// - ``tooEarlyToTell``: an early look at the latest few episodes (``EarlyLook``), never a pattern.
/// - ``strongPattern``: 20 episodes or more with data, and the interval's lower end at 2 or more.
/// - ``someEvidence``: otherwise, 10 episodes or more with data, and the interval's lower end above 1.
/// - ``earlySign``: any other pattern shown: few episodes, or an interval reaching down to 1 or
///   below.
///
/// Ordered from the least sure to the most.
public enum Certainty: Hashable, Sendable, Comparable {
    /// What came before the latest few episodes: a few say nothing of what tends to come before them.
    case tooEarlyToTell
    /// A pattern on few episodes, or with an interval reaching down to 1: it may not hold.
    case earlySign
    /// A pattern on enough episodes to take seriously, with an interval clear of 1.
    case someEvidence
    /// A pattern on many episodes, at least twice as likely by the interval's lower end.
    case strongPattern

    /// The episodes with data a strong pattern needs: 20.
    static let strongEpisodes = 20
    /// The interval's lower end a strong pattern needs: 2.
    static let strongLowerBound = 2.0
    /// The episodes with data some evidence needs: 10.
    static let someEpisodes = 10

    /// How sure a pattern on `episodes` episodes with data and the odds ratio `oddsRatio` is.
    init(episodes: Int, oddsRatio: ConditionalOddsRatio) {
        if episodes >= Self.strongEpisodes, oddsRatio.lowerBound >= Self.strongLowerBound {
            self = .strongPattern
        } else if episodes >= Self.someEpisodes, oddsRatio.lowerBound > 1 {
            self = .someEvidence
        } else {
            self = .earlySign
        }
    }
}
