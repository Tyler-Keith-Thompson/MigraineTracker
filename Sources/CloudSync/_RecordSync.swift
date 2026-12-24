import Afluent
import CloudKit
import Foundation

// A thin adapter over CloudKit's sync engine: the decisions (what to send, what to keep, what a
// failure means to the person) live in _DeviceSync, which the tests reach through a mock of this
// seam. What this file decides itself, how a CKRecord reads as a record of ours and what a CKError
// means, is in package functions the tests call directly, as no test can reach iCloud: CloudKit
// refuses a process without the app's iCloud entitlement, and the simulator's application
// identifier.
struct _RecordSync: RecordSync {
    private let engine = RecordSyncEngine()

    func account() -> any AsynchronousUnitOfWork<SyncAccount> {
        DeferredTask {
            do {
                let container = RecordSyncEngine.container
                switch try await container.accountStatus() {
                case .available:
                    return .available(identifier: try await container.userRecordID().recordName)
                case .noAccount:
                    return .noAccount
                case .restricted:
                    return .restricted
                case .couldNotDetermine, .temporarilyUnavailable:
                    return .temporarilyUnavailable
                @unknown default:
                    return .temporarilyUnavailable
                }
            } catch {
                throw RecordSyncEngine.reported(error, by: .accountStatus)
            }
        }
    }

    func fetchChanges(from state: Data?) -> any AsynchronousUnitOfWork<FetchedChanges> {
        let engine = engine
        return DeferredTask { try await engine.fetchChanges(from: state) }
    }

    func send(_ records: [CloudRecord], systemFields: [String: Data], from state: Data?) -> any AsynchronousUnitOfWork<SentChanges> {
        let engine = engine
        return DeferredTask { try await engine.send(records, systemFields: systemFields, from: state) }
    }

    func stop() -> any AsynchronousUnitOfWork<Void> {
        let engine = engine
        return DeferredTask { await engine.stop() }
    }
}
