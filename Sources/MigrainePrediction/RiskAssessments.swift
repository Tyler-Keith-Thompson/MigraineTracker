// Generic over the kind rather than keyed by the log's PainKind.Category: this module knows no kind
// of pain and stays free of the log, and the watch's report, which can't import the risk service,
// reads the same value the home screen does. Rejected: the type in MigraineRiskService, which the
// watch's side (WatchTransfer) doesn't build for; and MigrainePrediction importing MigraineLog for
// one dictionary key.
/// What working out the risk of each kind of pain came to: an assessment for each kind the person
/// has logged, or that the log couldn't be read, so no kind's risk could be worked out.
public enum RiskAssessments<Kind: Hashable & Sendable>: Hashable, Sendable {
    /// The assessment of each kind the person has logged at least once; a kind with no entries isn't
    /// in it.
    case assessed([Kind: RiskAssessment])
    /// The log couldn't be read, so there is no assessment of any kind.
    case unavailable

    /// The assessment of each kind the person has logged at least once, none when the log couldn't be
    /// read.
    public var byKind: [Kind: RiskAssessment] {
        switch self {
        case .assessed(let assessments): assessments
        case .unavailable: [:]
        }
    }

    /// The assessment of `kind`: its own when the person has logged it, ``MigrainePredictor/migrainesNeeded``
    /// entries to go when they haven't, and ``RiskAssessment/unavailable`` when the log couldn't be
    /// read.
    ///
    /// - Parameter kind: The kind whose risk to give.
    /// - Returns: Its assessment.
    public func assessment(of kind: Kind) -> RiskAssessment {
        switch self {
        case .assessed(let assessments): assessments[kind] ?? .insufficientData(.migraines(remaining: MigrainePredictor.migrainesNeeded))
        case .unavailable: RiskAssessment.unavailable
        }
    }
}
