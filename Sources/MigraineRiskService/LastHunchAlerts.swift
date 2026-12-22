import Foundation
import Synchronization

// A Mutex rather than an actor, as LastAlertRecords: only the queue's jobs read and write it, one at
// a time, so it needs no hops, only to be Sendable. A class so the service's copies share it.
/// When a notification of each hunch last went out, as the service last knew it, for when the store
/// couldn't keep the record or can't give it back.
final class LastHunchAlerts: Sendable {
    private let value = Mutex<[UUID: Date]?>(nil)

    /// The records, or `nil` before the first was known.
    var records: [UUID: Date]? {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }
}
