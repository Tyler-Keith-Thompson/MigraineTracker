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
// prior alone. Every other number, and every missing indicator, is centred on 0 and held tighter,
// as no study speaks for it and a few migraines would otherwise let it fit their chance weather.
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
    /// The width of every other weight's prior, an indicator's included: a quarter.
    static let uninformedDeviation = 0.25
    /// The intercept's prior: centred on even odds and wide enough to say nothing, so the person's
    /// own rate of migraines sets it.
    static let intercept = FeaturePrior(mean: 0, deviation: 10)

    /// The priors the literature gives, by the feature's place in a ``FeatureVector``; every other
    /// feature takes ``uninformed``.
    ///
    /// The places are the vector's: 2 and 5 the weather's pressure change over the last 3 and 24
    /// hours, 14 its change over the next 24, 15 its low of the next 24 less the hour's, 18 the
    /// temperature's change over the next 24, 21 the humidity's, and with the conditions 25 the
    /// temperature's change over the last 24 and 37 the humidity's.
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

    /// The prior of each of a scaled row's `width` numbers: each feature's, then each indicator's
    /// (``uninformed``).
    static func priors(width: Int) -> [FeaturePrior] {
        let count = width / 2
        return (0 ..< width).map { column in
            column < count ? informed[column] ?? uninformed : uninformed
        }
    }
}
