import MigraineLog
import MigrainePrediction
import Synchronization

// A Mutex rather than an actor, as LastAlertRecords: only the queue's jobs read and write it, one
// at a time, so it needs no hops, only to be Sendable. A class so the service's copies share it.
/// The risks last worked out, and what they were worked out from, so a risk asked for again before
/// any of that changed is given at once rather than worked out again.
final class LastAssessment: Sendable {
    private struct Kept {
        let inputs: RiskInputs
        let assessments: RiskAssessments<PainKind.Category>
    }

    private let value = Mutex<Kept?>(nil)

    /// The risks kept, when they were worked out from `inputs`.
    func assessments(from inputs: RiskInputs) -> RiskAssessments<PainKind.Category>? {
        value.withLock { kept in kept.flatMap { $0.inputs == inputs ? $0.assessments : nil } }
    }

    /// Keeps `assessments`, worked out from `inputs`, in place of any kept before.
    func keep(_ assessments: RiskAssessments<PainKind.Category>, from inputs: RiskInputs) {
        value.withLock { $0 = Kept(inputs: inputs, assessments: assessments) }
    }
}
