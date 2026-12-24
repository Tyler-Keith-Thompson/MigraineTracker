import Foundation
import SharingRecord
import Synchronization

// Shared by the encoder, which HTTPDestination holds and calls, and the destination, which records
// what PostHog took once HTTPDestination's receive returns: so the record is written before the
// delivery lets the records go, and a process ending in between leaves them in the store, sent again
// and recorded then. Keyed by record, so batches never mix. A Mutex rather than an actor:
// HTTPDestination calls the encoder synchronously, and each call holds it for a dictionary update.
/// Each event's JSON as the encoder wrote it into a request, then, once PostHog took the request,
/// the item recording it, until the destination takes those of its batch.
final class TakenEvents: Sendable {
    private let events = Mutex(Ledger())

    private struct Ledger {
        /// Each record's event as written into a request, by the record's identifier.
        var written: [UUID: String] = [:]
        /// Each record's item, once PostHog took the request holding it, by the record's identifier.
        var taken: [UUID: SharedItem] = [:]
    }

    /// Notes `json`, the event of the record `recordID` as written into a request.
    ///
    /// - Parameters:
    ///   - json: The event's object, exactly as the request holds it.
    ///   - recordID: The record's identifier.
    func wrote(_ json: String, for recordID: UUID) {
        events.withLock { $0.written[recordID] = json }
    }

    /// The JSON written for each of `recordIDs`, in their order, or nil when one wasn't written.
    ///
    /// - Parameter recordIDs: The identifiers of a request's records.
    func written(for recordIDs: [UUID]) -> [String]? {
        events.withLock { ledger in
            let written = recordIDs.compactMap { ledger.written[$0] }
            return written.count == recordIDs.count ? written : nil
        }
    }

    /// Notes each of `items` as taken, under its record's identifier, its own.
    ///
    /// - Parameter items: The items of a request PostHog took.
    func took(_ items: [SharedItem]) {
        events.withLock { ledger in
            for item in items {
                ledger.taken[item.id] = item
            }
        }
    }

    /// The items taken of `recordIDs`, in their order, forgetting everything noted of them.
    ///
    /// - Parameter recordIDs: The identifiers of a batch's records.
    /// - Returns: An item for each record PostHog took.
    func items(of recordIDs: [UUID]) -> [SharedItem] {
        events.withLock { ledger in
            recordIDs.compactMap { recordID in
                ledger.written[recordID] = nil
                return ledger.taken.removeValue(forKey: recordID)
            }
        }
    }
}
