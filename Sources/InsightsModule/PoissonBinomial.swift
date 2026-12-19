import Foundation

// Written by hand: swift-numerics has no distributions, and no package the project builds on has a
// Poisson binomial. A few dozen lines of a well-known recurrence cost less than a dependency for
// them.
//
// Kept as logarithms, and tilted rather than worked out again: a year of daily episodes is hundreds
// of trials, whose far counts' chances fall below the smallest Double, and the odds ratio's interval
// asks for the distribution under a hundred odds ratios or so. Tilting the counts' chances by ψ^s is
// the same as moving each trial's chance to ψ·q / (ψ·q + 1 − q), so one O(n²) pass serves every ψ
// at O(n) each.
/// The distribution of a sum of independent yes-or-no trials, each with a chance of its own, and the
/// same trials with the odds of each moved by one factor.
struct PoissonBinomial {
    /// The natural logarithm of the chance of each count, from 0 to the number of trials.
    let logProbabilities: [Double]

    /// The distribution of the count of trials that come out yes, each with its chance in `chances`.
    ///
    /// - Complexity: O(*n*²) for *n* trials.
    init(chances: [Double]) {
        var logProbabilities = [0.0]
        for chance in chances {
            let yes = log(chance)
            let no = log1p(-chance)
            var next = Array(repeating: -Double.infinity, count: logProbabilities.count + 1)
            for (count, logProbability) in logProbabilities.enumerated() {
                next[count] = Self.logSum(next[count], logProbability + no)
                next[count + 1] = logProbability + yes
            }
            logProbabilities = next
        }
        self.logProbabilities = logProbabilities
    }

    /// The chance of each count when the odds of every trial are e^`logOddsRatio` times their own.
    ///
    /// - Complexity: O(*n*) for *n* trials.
    func probabilities(logOddsRatio: Double) -> [Double] {
        let weights = logProbabilities.enumerated().map { count, logProbability in
            // A count with no chance stays at none, whatever the tilt (−∞ + 0·∞ would be NaN).
            logProbability == -.infinity ? -.infinity : logProbability + Double(count) * logOddsRatio
        }
        // Every trial's chance is a probability, so the count of none, at least, has one.
        let largest = weights.max() ?? 0
        let scaled = weights.map { exp($0 - largest) }
        let total = scaled.reduce(0, +)
        return scaled.map { $0 / total }
    }

    /// The chance of `count` or more when the odds of every trial are e^`logOddsRatio` times their own.
    ///
    /// - Complexity: O(*n*) for *n* trials.
    func atLeast(_ count: Int, logOddsRatio: Double = 0) -> Double {
        let probabilities = probabilities(logOddsRatio: logOddsRatio)
        guard count > 0 else { return 1 }
        guard count < probabilities.count else { return 0 }
        return min(1, probabilities[count...].reduce(0, +))
    }

    /// The chance of `count` or fewer when the odds of every trial are e^`logOddsRatio` times their
    /// own.
    ///
    /// - Complexity: O(*n*) for *n* trials.
    func atMost(_ count: Int, logOddsRatio: Double = 0) -> Double {
        let probabilities = probabilities(logOddsRatio: logOddsRatio)
        guard count >= 0 else { return 0 }
        guard count < probabilities.count - 1 else { return 1 }
        return min(1, probabilities[...count].reduce(0, +))
    }

    /// log(e^`first` + e^`second`), without leaving the logarithms.
    private static func logSum(_ first: Double, _ second: Double) -> Double {
        let larger = max(first, second)
        guard larger > -.infinity else { return -.infinity }
        return larger + log1p(exp(min(first, second) - larger))
    }
}
