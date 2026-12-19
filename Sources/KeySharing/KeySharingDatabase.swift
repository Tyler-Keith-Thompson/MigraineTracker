import Afluent
import DependencyInjection
import Foundation
import Mockable

// Units of work rather than async functions: a test's stub then returns a DeferredTask that waits
// on a gate the test opens, which Mockable's producers, being synchronous, can't do themselves; and
// a call's cancellation reaches the CloudKit call through the work's own execute().
/// The zone of the person's private iCloud database that their devices share data keys through:
/// the seam over CloudKit.
///
/// Each call returns work that runs when it is executed, and throws ``KeySharingError`` alone.
@Mockable
package protocol KeySharingDatabase: Sendable {
    /// Whether the person is signed in to iCloud and lets the app use it.
    ///
    /// - Returns: Work that throws ``KeySharingError`` when iCloud can't say.
    func accountIsAvailable() -> any AsynchronousUnitOfWork<Bool>

    /// Every device and envelope the zone holds, or nil when there is no such zone yet.
    ///
    /// - Returns: Work that throws ``KeySharingError`` when the zone can't be read.
    func records() -> any AsynchronousUnitOfWork<KeyRecords?>

    /// Makes the zone; does nothing when it is there already.
    ///
    /// - Returns: Work that throws ``KeySharingError`` when it can't be made.
    func createZone() -> any AsynchronousUnitOfWork<Void>

    /// Saves `records` in the zone, each in place of any record of the same name, all or none.
    ///
    /// - Returns: Work that throws ``KeySharingError/zoneMissing`` when there is no zone, or another
    ///   ``KeySharingError`` when they can't be saved.
    func save(_ records: KeyRecords) -> any AsynchronousUnitOfWork<Void>
}

extension Container {
    // Unique: the conformer holds nothing, and reaches the container for each call.
    /// The iCloud zone the person's devices share data keys through.
    package static let keySharingDatabase = Factory { _KeySharingDatabase() as KeySharingDatabase }
}
