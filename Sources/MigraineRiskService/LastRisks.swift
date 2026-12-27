import Foundation
import MigraineLog
import MigrainePrediction
import Synchronization

// Apart from LastAssessment, which holds only risks worked out in full and is what decides whether a
// risk asked for is worked out again: a risk kept here answers no one who asks for the risk now.
// A Mutex rather than an actor, as LastAssessment: the queue's jobs write it one at a time, and a
// caller reads it without waiting for the job under way. A class so the service's copies share it.
/// The risk last worked out for each kind in this process, in full or in part, and when.
final class LastRisks: Sendable {
    private let risks = Mutex<[PainKind.Category: WorkedOutRisk]>([:])

    /// The risk last worked out for `kind`, or `nil` when there is none.
    subscript(kind: PainKind.Category) -> WorkedOutRisk? {
        risks.withLock { $0[kind] }
    }

    // A kind whose risk couldn't be worked out this time, or had no weather recent enough, leaves the
    // one before, which its time still describes. A kind with no model any more, or no entry, has no
    // risk to tell, so its earlier one goes.
    /// Takes in `assessments`, worked out at `date`.
    func record(_ assessments: RiskAssessments<PainKind.Category>, at date: Date) {
        guard case .assessed(let byKind) = assessments else { return }
        risks.withLock { risks in
            let earlier = risks
            risks = byKind.reduce(into: [:]) { kept, assessed in
                switch assessed.value {
                case .risk(let risk): kept[assessed.key] = WorkedOutRisk(risk: risk, workedOutAt: date)
                case .noRecentWeather, .unavailable: kept[assessed.key] = earlier[assessed.key]
                case .insufficientData: break
                }
            }
        }
    }
}
