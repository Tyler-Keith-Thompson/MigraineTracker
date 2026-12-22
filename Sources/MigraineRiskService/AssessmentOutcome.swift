import MigraineLog
import MigrainePrediction

/// The risks worked out at one time, and whether they may be given again until what they were
/// worked out from changes: every kind's was worked out, and every model kept, fitted with the
/// Health data when there was any to read, and the risk of now worked out with the recent Health data
/// and the forecast when there was a place to read it at.
struct AssessmentOutcome {
    /// The risk of each kind, or that the log couldn't be read.
    let assessments: RiskAssessments<PainKind.Category>
    /// Whether nothing went wrong that the next risk should try again.
    let isSettled: Bool
}
