import MigraineLog
import MigrainePrediction
import Synchronization

// A Mutex rather than an actor: only the queue's jobs read and write it, one at a time, so it needs
// no hops, only to be Sendable. A class so the service's copies share it.
/// The alert record of the last risk worked out of each kind, for when the store couldn't keep it or
/// can't give it back.
final class LastAlertRecords: Sendable {
    private let value = Mutex<[PainKind.Category: HighRiskAlert]>([:])

    /// The record of `kind`, or `nil` before its first risk was recorded.
    subscript(kind: PainKind.Category) -> HighRiskAlert? {
        get { value.withLock { $0[kind] } }
        set { value.withLock { $0[kind] = newValue } }
    }
}
