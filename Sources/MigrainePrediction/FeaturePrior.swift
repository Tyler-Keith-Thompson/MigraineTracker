// The literature agrees on the direction for the pressure and little more. Falling pressure comes
// before migraines in diaries and clinic series (Kelman 2007, half of 1,207 patients naming the
// weather; Prince 2004; Kimoto 2011, attacks on days the pressure fell; Okuma 2015, falls of 6 to
// 10 hPa the day of an attack), but the prospective and pooled studies find the effect small and
// uneven across people (Zebenholzer 2011; Li 2025, which also finds temperature drops and humidity
// rises weakly linked). So each prior below says only the direction: a mean a fifth of its own
// width from 0, on features standardised to one deviation, so a fall of two deviations over a day
// moves the odds by about a fifth from the prior alone, and the person's own hours outweigh it
// after a migraine or two. The four pressure columns that read the same front (the last 3 and 24
// hours, the next 24 and the low ahead) each carry the small mean, so a deep front that moves all
// four lifts the odds about twofold before any data: a moderate risk, never a high one, on the
// prior alone. Every other number of the pressure is centred on 0 and held tighter, as no study
// speaks for it.
//
// The rest of the vector, some hundred and seventy numbers and an indicator for each that is
// sometimes missing, is read from the first entry on, when any weather, night or meal before one
// entry looks like a pattern. So each group of them shares one small budget of variance: however many
// numbers a group has, together they can move the log odds of an ordinary hour by about the budget's
// root. The budget is a four-thousandth for each day of hours before an attack: with one attack the
// group says next to nothing, and with each attack logged a real effect of the person's own has more
// room to show, with no step where a model changes.
//
// Chosen on synthetic histories, every column varying, at 5, 10, 30 and 60 entries, and measured once
// on others: 200 histories of each of seven kinds at 1, 5, 10 and 30 entries. Rejected: a quarter
// deviation for every number, the same as the pressure's, which PainLogRiskTests finds 0.05 to 0.09
// worse in log loss than the pressure alone, and a thousandth an attack, up to 0.002 worse at 10
// entries. This one is at most 0.0005 worse, where two migraines in five go unlogged. No budget at all
// did as well there, in the histories where poor sleep brought the pain too; these numbers are kept,
// and their budget grows, for the person whose own pattern is stronger.
//
// What the person logged is on a scale of its own, 0 when there is nothing, so it moves neither the
// risk nor its spread on the days without an entry, and can be given more room: most to how lately a
// kind started, some to the day's count, little to the week's, which would otherwise soak up what the
// other two say while it is seldom 0.
/// The Gaussian prior on one weight of the Bayesian logistic regression: its mean and its standard
/// deviation, on the standardised scale of ``StandardScaler``.
struct FeaturePrior: Hashable, Sendable {
    /// The prior's mean.
    let mean: Double
    /// The prior's standard deviation, above 0.
    let deviation: Double

    /// The prior's precision: one over its variance.
    var precision: Double {
        1 / (deviation * deviation)
    }

    /// The width of a prior the literature speaks for: half a deviation of the feature.
    static let informedDeviation = 0.5
    /// The width of the pressure's every other weight's prior, and the most any group's may have: a
    /// quarter.
    static let uninformedDeviation = 0.25
    /// The intercept's prior: centred on even odds and wide enough to say nothing, so the person's
    /// own rate of migraines sets it.
    static let intercept = FeaturePrior(mean: 0, deviation: 10)

    /// The priors the literature gives, by the feature's place in a ``FeatureVector``.
    ///
    /// The places are the vector's: 2 and 5 the weather's pressure change over the last 3 and 24
    /// hours, 14 its change over the next 24, 15 its low of the next 24 less the hour's, 18 the
    /// temperature's change over the next 24, 21 the humidity's, and with the conditions 25 the
    /// temperature's change over the last 24 and 37 the humidity's, both of which keep only the mean
    /// and share their group's budget.
    static let informed: [Int: FeaturePrior] = [
        2: FeaturePrior(mean: -0.1, deviation: informedDeviation),
        5: FeaturePrior(mean: -0.1, deviation: informedDeviation),
        14: FeaturePrior(mean: -0.1, deviation: informedDeviation),
        15: FeaturePrior(mean: -0.1, deviation: informedDeviation),
        18: FeaturePrior(mean: -0.05, deviation: informedDeviation),
        21: FeaturePrior(mean: 0.05, deviation: informedDeviation),
        25: FeaturePrior(mean: -0.05, deviation: informedDeviation),
        37: FeaturePrior(mean: 0.05, deviation: informedDeviation)
    ]

    /// The prior of a weight no study speaks for.
    static let uninformed = FeaturePrior(mean: 0, deviation: uninformedDeviation)

    /// The variance each group's numbers and missing indicators share for each day of hours before an
    /// attack.
    static let groupVariancePerAttack = 0.00025
    /// The variance of a logged kind's three weights: the day's count, the week's, and how lately.
    static let loggedPainVariances = [0.1, 0.02, 1]
    /// The variance of a trigger's weight.
    static let loggedTriggerVariance = 0.01

    /// The prior of each of a scaled row's numbers that varied over the examples: each feature's, then
    /// each indicator's.
    ///
    /// - Parameters:
    ///   - varies: Whether each number of a scaled row varied, each feature's scaled value first, then
    ///     each one's indicator.
    ///   - attacks: How many days of hours before an attack the examples hold, above 0.
    static func priors(varying varies: [Bool], attacks: Double) -> [FeaturePrior] {
        let columns = varies.indices.filter { varies[$0] }.map { Column($0) }
        let sizes = Dictionary(grouping: columns.filter(\.sharesBudget), by: \.group).mapValues(\.count)
        return columns.map { column in
            let mean = column.isIndicator ? 0 : informed[column.feature]?.mean ?? 0
            if let size = sizes[column.group], column.sharesBudget {
                let share = groupVariancePerAttack * attacks / Double(size)
                return FeaturePrior(mean: mean, deviation: min(uninformedDeviation, share.squareRoot()))
            }
            switch column.group {
            case .loggedPain:
                return FeaturePrior(mean: mean, deviation: loggedPainVariances[column.placeInGroup % loggedPainVariances.count].squareRoot())
            case .loggedTriggers:
                return FeaturePrior(mean: mean, deviation: loggedTriggerVariance.squareRoot())
            default:
                return informed[column.feature] ?? uninformed
            }
        }
    }

    /// One of a scaled row's numbers.
    private struct Column {
        /// The place of the feature it is the value or the indicator of.
        let feature: Int
        /// Whether it says the feature is missing.
        let isIndicator: Bool

        /// The row's number at `index`.
        init(_ index: Int) {
            isIndicator = index >= FeatureVector.count
            feature = isIndicator ? index - FeatureVector.count : index
        }

        /// The group its feature is in.
        var group: FeatureGroup {
            FeatureGroup.columns[feature]
        }

        /// How many of the group's features come before its own, in the group's first run.
        var placeInGroup: Int {
            // Every group holds the column's own feature, so it has a first place.
            feature - (FeatureGroup.columns.firstIndex(of: group) ?? feature)
        }

        // The pressure's own numbers keep priors of their own; whether it is missing says no more than
        // any other number without a study behind it.
        /// Whether its prior is a share of its group's budget.
        var sharesBudget: Bool {
            switch group {
            case .pressure, .barometer, .weatherAhead: isIndicator
            case .loggedPain, .loggedTriggers: false
            default: true
            }
        }
    }
}
