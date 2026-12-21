import Afluent
import DependencyInjection
import Foundation
import Mockable

// Units of work rather than async functions, as KeySharingDatabase is: a test's stub returns a
// DeferredTask that waits on a gate the test opens, and a call's cancellation reaches CloudKit
// through the work's own execute().
// The state goes in and comes back out rather than staying inside the conformer: the sync keeps it
// in its own file, and only once what a fetch brought is kept beside it, so a fetch whose records
// were lost (the app ended first) is fetched again from the state before it.
/// The zone of the person's private iCloud database that their devices sync sealed records
/// through: the seam over CloudKit's sync engine.
///
/// Each call returns work that runs when it is executed, and throws ``RecordSyncError`` alone.
@Mockable
package protocol RecordSync: Sendable {
    /// The person's iCloud account as the app may use it.
    ///
    /// - Returns: Work that throws ``RecordSyncError`` when iCloud can't say.
    func account() -> any AsynchronousUnitOfWork<SyncAccount>

    /// What changed in the zone since `state`.
    ///
    /// - Parameter state: Where the last fetch or send left the sync, or nil for none yet: every
    ///   record the zone holds.
    /// - Returns: Work that throws ``RecordSyncError`` when the zone can't be read, and
    ///   ``RecordSyncError/accountChanged`` when the account changed meanwhile.
    func fetchChanges(from state: Data?) -> any AsynchronousUnitOfWork<FetchedChanges>

    /// Saves `records` in the zone, each in place of the version of the same name it holds; the
    /// zone is made when it isn't there.
    ///
    /// - Parameters:
    ///   - records: The records to save.
    ///   - systemFields: The system fields of the version iCloud holds of some of them, by record
    ///     name, kept from an earlier launch: a record goes with those learned since launch, else
    ///     with these, else with none.
    ///   - state: Where the last fetch or send left the sync, or nil for none yet.
    /// - Returns: Work that yields what came of each record, and throws ``RecordSyncError`` when
    ///   none could be sent.
    func send(_ records: [CloudRecord], systemFields: [String: Data], from state: Data?) -> any AsynchronousUnitOfWork<SentChanges>

    /// Stops syncing and forgets whatever came from iCloud since the last call.
    ///
    /// - Returns: Work that never throws but `CancellationError`.
    func stop() -> any AsynchronousUnitOfWork<Void>
}

extension Container {
    // Cached: the conformer holds the sync engine, which runs for as long as the app does once
    // started, and takes iCloud's pushes.
    /// The iCloud zone the person's devices sync sealed records through.
    package static let recordSync = Factory(scope: .cached) { _RecordSync() as RecordSync }
}
