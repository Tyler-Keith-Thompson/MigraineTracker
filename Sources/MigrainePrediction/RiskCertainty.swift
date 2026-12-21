// The same four words as the insights' patterns (InsightsModule's Certainty), so the person reads
// one scale across the app; a type of its own, as this module can't import that one and the rule
// is another: here it is the posterior's spread at the hour, not a count of episodes.
/// How sure a risk is, in words, from how wide its 80% interval is: the odds at the interval's top
/// over the odds at its bottom.
///
/// - ``strongPattern``: the odds within a threefold range.
/// - ``someEvidence``: within a sixfold range.
/// - ``earlySign``: within a twelvefold range.
/// - ``tooEarlyToTell``: wider.
///
/// Ordered from the least sure to the most.
public enum RiskCertainty: String, Hashable, Sendable, Comparable, CaseIterable, Codable {
    // The raw values may travel in a report: never rename them.
    /// The interval spans more than a twelvefold range of odds: a migraine or two say little yet.
    case tooEarlyToTell
    /// The interval spans up to a twelvefold range: the risk may move a level or two as more is
    /// logged.
    case earlySign
    /// The interval spans up to a sixfold range: about a level either way.
    case someEvidence
    /// The interval spans up to a threefold range: the risk's level mostly holds.
    case strongPattern

    // Tied to the levels' steps (RiskLevel): the moderate level spans a twofold range of odds, so an
    // interval within threefold reaches at most a step past the level it centres on, within sixfold
    // about a step either way, and past twelvefold it reaches across all three levels, which is too
    // early to say anything of. Fitted to fronts that come before every migraine, two migraines read
    // too early to tell, five an early sign and ten some evidence at the falls (the tests pin it),
    // as each hour counts a 24th of an observation (BayesianLogisticRegression). Rejected: half these
    // widths, under which even ten migraines that all followed a front read too early to tell.
    /// The widest range of odds a strong pattern's interval spans: 3.
    public static let strongSpread = 3.0
    /// The widest range some evidence's interval spans: 6.
    public static let someSpread = 6.0
    /// The widest range an early sign's interval spans: 12.
    public static let earlySpread = 12.0

    /// How sure a risk with the interval `interval` is.
    ///
    /// - Parameter interval: The risk's 80% interval, between 0 and 1; one touching 0 or 1, or not a
    ///   number, is ``tooEarlyToTell``.
    public init(interval: ClosedRange<Double>) {
        let spread = (interval.upperBound / (1 - interval.upperBound)) / (interval.lowerBound / (1 - interval.lowerBound))
        self = if !spread.isFinite || spread > Self.earlySpread {
            .tooEarlyToTell
        } else if spread > Self.someSpread {
            .earlySign
        } else if spread > Self.strongSpread {
            .someEvidence
        } else {
            .strongPattern
        }
    }

    public static func < (lhs: RiskCertainty, rhs: RiskCertainty) -> Bool {
        allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0
    }
}
