import Foundation

// Exact and conditional rather than Mantel-Haenszel's estimate with a normal approximation: with a
// handful of episodes the approximation's interval and p-value are poor, and Mantel-Haenszel's
// estimate can fall outside the exact interval, while the conditional estimate always lies in it.
// The exact distribution is worked out once for every odds ratio (PoissonBinomial), so a year of
// daily episodes costs a few milliseconds an event.
/// How much more often an event came before episodes than before their controls, as an odds ratio
/// conditional on each matched set's count of exposed members, with its exact 95% interval and the
/// exact one-sided p-value against odds above 1.
///
/// Given how many members of a set the event came before, the chance that the episode is one of
/// them is `ψ·t / (ψ·t + n − t)` for a set of `n` members, `t` of them exposed, under an odds ratio
/// `ψ`. The count of exposed episodes over every informative set (one whose members weren't all
/// exposed, nor all unexposed) is then a sum of independent trials, whose exact distribution gives:
///
/// - **The estimate**: the conditional maximum likelihood estimate, the `ψ` under which the expected
///   count is the count seen; 0 when no episode was exposed, infinite when every informative one was.
/// - **The interval**: the `ψ` from which a count at least as high has a 2.5% chance, to the `ψ` from
///   which a count at most as high has one; 0 below when no episode was exposed, infinite above when
///   every informative one was.
/// - **The p-value**: the chance of a count at least as high when `ψ` is 1, the one-sided test of no
///   difference against odds above 1.
///
/// With no informative set, nothing is known: the estimate is 1, the interval runs from 0 to
/// infinity, and the p-value is 1.
public struct ConditionalOddsRatio: Hashable, Sendable {
    /// The conditional maximum likelihood estimate.
    public let estimate: Double
    /// The lower end of the exact 95% interval.
    public let lowerBound: Double
    /// The upper end of the exact 95% interval, infinite when every informative episode was exposed.
    public let upperBound: Double
    /// The exact one-sided p-value against odds above 1: the chance, were the event no more common
    /// before episodes than before their controls, that it came before as many episodes as it did or
    /// more.
    public let pValue: Double

    /// The two-sided level of the interval: 95%.
    static let intervalLevel = 0.95
    // A trillionth of the logarithm is far less than any test, or any card, can tell apart, and
    // takes 47 halvings of the span of 100.
    /// How close the bisection brings the logarithm of each odds ratio to its root.
    static let tolerance = 1e-12
    /// How many halvings run between checks for cancellation.
    static let stepsBetweenChecks = 16

    /// The odds ratio of `sets`.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before the search ends.
    /// - Complexity: O(*k*²) for *k* informative sets, once, then O(*k*) for each of the
    ///   bisection's steps.
    init(sets: [MatchedSet]) throws(CancellationError) {
        let informative = sets.filter(\.isInformative)
        let exposedCases = informative.filter(\.caseExposed).count
        guard !informative.isEmpty else {
            self.init(estimate: 1, lowerBound: 0, upperBound: .infinity, pValue: 1)
            return
        }
        let tail = (1 - Self.intervalLevel) / 2
        let distribution = PoissonBinomial(chances: informative.map { $0.caseExposureProbability(oddsRatio: 1) })
        let estimate: Double = switch exposedCases {
        case 0: 0
        case informative.count: .infinity
        default:
            try Self.root { logOddsRatio in
                informative.reduce(0) { $0 + $1.caseExposureProbability(oddsRatio: exp(logOddsRatio)) } - Double(exposedCases)
            }
        }
        let lowerBound = exposedCases == 0 ? 0 : try Self.root { distribution.atLeast(exposedCases, logOddsRatio: $0) - tail }
        let upperBound = exposedCases == informative.count
            ? .infinity
            : try Self.root { tail - distribution.atMost(exposedCases, logOddsRatio: $0) }
        self.init(estimate: estimate, lowerBound: lowerBound, upperBound: upperBound, pValue: distribution.atLeast(exposedCases))
    }

    /// An odds ratio as given.
    init(estimate: Double, lowerBound: Double, upperBound: Double, pValue: Double) {
        self.estimate = estimate
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.pValue = pValue
    }

    // Bisection on the logarithm, which every function here rises with: robust where the slope
    // vanishes, as a tail's does far from the count seen.
    /// The odds ratio at which `rising`, a function of its logarithm that rises with it, crosses 0,
    /// held within e^±50.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before the search ends.
    private static func root(of rising: (Double) -> Double) throws(CancellationError) -> Double {
        var low = -50.0
        var high = 50.0
        var steps = 0
        while high - low > tolerance {
            if steps % stepsBetweenChecks == 0, Task.isCancelled {
                throw CancellationError()
            }
            steps += 1
            let middle = (low + high) / 2
            if rising(middle) < 0 {
                low = middle
            } else {
                high = middle
            }
        }
        return exp((low + high) / 2)
    }
}
