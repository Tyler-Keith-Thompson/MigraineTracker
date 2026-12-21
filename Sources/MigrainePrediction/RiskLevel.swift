/// How likely a migraine is to start in the next 24 hours, in three steps, against the person's
/// usual chance.
///
/// The level is where the odds of the risk's median (``MigraineRisk/median``) stand against the
/// odds of the person's usual chance (the mean risk the model gives the hours it was fitted to):
/// below twice those odds is ``low``, from twice to below four times is ``moderate``, and four
/// times and above is ``high``.
public enum RiskLevel: String, CaseIterable, Hashable, Sendable, Codable {
    // The raw values travel to the watch (WatchTransfer's PressureReport) and are kept in the stored
    // model: never rename them.
    /// The weather looks like the hours that weren't followed by a migraine.
    case low
    /// The odds of a migraine are at least twice the person's usual.
    case moderate
    /// The odds of a migraine are at least four times the person's usual.
    case high

    // Against the person's own usual chance rather than fixed probabilities: the model is fitted to
    // every hour as it is, so its probability is a real chance, which for someone with a few
    // migraines a month is a few percent most hours and stays far below any fixed cut such as a
    // half. Odds rather than the ratio of probabilities, so the levels mean the same for someone
    // whose usual chance is high. Twice the usual odds is where a risk stands out from the hour to
    // hour spread of a model of few migraines; four times is about what the strongest weather
    // associations in the studies reach (FeaturePrior) together with the person's own pattern, rare
    // enough that a notification of it is worth sending. Rejected: the class weighting the earlier
    // model used to put 0.5 at the usual chance, which distorts the posterior's spread.
    /// The odds ratio where ``moderate`` begins.
    public static let moderateFromOddsRatio = 2.0
    /// The odds ratio where ``high`` begins.
    public static let highFromOddsRatio = 4.0

    /// The level of a risk of `probability` for a person whose usual chance is `usualProbability`.
    ///
    /// - Parameters:
    ///   - probability: The chance of a migraine, from 0 to 1.
    ///   - usualProbability: The person's usual chance, above 0 and below 1.
    ///   A probability that isn't a number, or a usual chance outside that, gives ``low``.
    public init(probability: Double, usualProbability: Double) {
        guard usualProbability > 0, usualProbability < 1 else {
            self = .low
            return
        }
        // A probability of 1 has infinite odds, and so is high; one that isn't a number compares
        // false and is low.
        let ratio = (probability / (1 - probability)) / (usualProbability / (1 - usualProbability))
        self = if ratio >= Self.highFromOddsRatio {
            .high
        } else if ratio >= Self.moderateFromOddsRatio {
            .moderate
        } else {
            .low
        }
    }
}
