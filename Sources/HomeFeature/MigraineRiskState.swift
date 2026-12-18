import MigraineLog
import MigrainePrediction

/// What the home screen's risk section shows: the risks of every kind once the first are worked out,
/// and nothing until then.
enum MigraineRiskState: Equatable {
    /// The risks are being worked out; the section shows nothing, so the screen doesn't flicker.
    case waiting
    /// The risk of each kind the person has logged, or that the log couldn't be read.
    case assessed(RiskAssessments<PainKind.Category>)

    // Any kind's, not only the main kind's: a notification goes out when any kind's risk turns high.
    /// Whether the section shows a risk of any kind, under which the offer of a notification goes.
    var showsRisk: Bool {
        guard case .assessed(let assessments) = self else { return false }
        return assessments.byKind.values.contains { if case .risk = $0 { true } else { false } }
    }
}
