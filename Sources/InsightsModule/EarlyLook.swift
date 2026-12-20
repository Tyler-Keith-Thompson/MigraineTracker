import Foundation

// A base rate on the person's ordinary days rather than a statistic: a few episodes can't carry one.
// Rejected: the conditional odds ratio from the first episodes, whose interval from one to four
// matched sets runs from near 0 to infinity and whose p-value can never pass the Benjamini-Hochberg
// correction, so it would show nothing while claiming rigour; and a one-directional design for the
// episodes still waiting for their week after, comparing them with the weeks before alone, which
// reads any event growing more common week on week as coming before them.
// One look over the latest episodes rather than one each: the same event before each of them
// reads as one finding, said once with how many it came before, not repeated a card an episode.
/// What came before the latest episodes that is rare on the person's ordinary days: a first look,
/// from the first episode logged, long before patterns can be looked for.
///
/// Each sign is an ``Exposure`` that came before at least one of the episodes looked at, and before
/// fewer than a quarter of the ordinary days of the 90 days before them, pooled over the episodes
/// (each hour counted once; a day counts as one the event came before when it came before one of
/// its hours). The signs come most episodes first, then rarest, then in the order of
/// `Exposure.allCases`, three at most. A look with no signs still stands: nothing the insights check
/// was rare before the episodes.
///
/// A few episodes say nothing about what tends to come before them, so every early look is
/// ``Certainty/tooEarlyToTell``.
public struct EarlyLook: Hashable, Sendable {
    /// When each episode looked at started, latest first.
    public let starts: [Date]
    /// The rare events that came before them, in the order they show.
    public let signs: [EarlySign]

    /// A look as given.
    ///
    /// - Parameters:
    ///   - starts: When each episode looked at started, latest first.
    ///   - signs: The rare events that came before them, in the order they show.
    public init(starts: [Date], signs: [EarlySign]) {
        self.starts = starts
        self.signs = signs
    }

    /// How sure a look at a few episodes is: too early to tell.
    public var certainty: Certainty {
        .tooEarlyToTell
    }
}
