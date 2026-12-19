import Afluent
import CloudKit
import Foundation

// A thin adapter over CloudKit's private database: the decisions (which records to write, what to
// keep) live in KeySharingPass, which the tests reach through a mock of this seam. What this file
// decides itself, how a CKRecord reads as a record of ours and what a CKError means, is in
// package functions the tests call directly, as no test can reach iCloud: CloudKit refuses a
// process without the app's iCloud entitlement.
//
// The private database, so only the person's own devices, signed in to their Apple Account, see
// the records; and a zone of its own, so the records can be read whole by change fetches, which
// need no query index set up on the server.
// The container is made for each call rather than kept: CKContainer is cheap to make, and a
// container made where the seam is resolved would trap in a process without the entitlement even
// when no call is made.
struct _KeySharingDatabase: KeySharingDatabase {
    func accountIsAvailable() -> any AsynchronousUnitOfWork<Bool> {
        DeferredTask {
            do {
                return try await Self.container.accountStatus() == .available
            } catch {
                throw KeySharingError(error)
            }
        }
    }

    func records() -> any AsynchronousUnitOfWork<KeyRecords?> {
        DeferredTask { try await Self.changes() }
    }

    func createZone() -> any AsynchronousUnitOfWork<Void> {
        DeferredTask {
            do {
                let results = try await Self.container.privateCloudDatabase.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zone)], deleting: [])
                for case .failure(let error) in results.saveResults.values {
                    throw error
                }
            } catch {
                throw KeySharingError(error)
            }
        }
    }

    // In place of any record of the same name, whatever the server holds: a device's record and
    // each envelope are written whole, so there is nothing of an earlier write to merge.
    func save(_ records: KeyRecords) -> any AsynchronousUnitOfWork<Void> {
        DeferredTask { try await Self.save(records) }
    }

    /// Every record of the zone, read by change fetches, or nil when there is no zone.
    private static func changes() async throws(KeySharingError) -> KeyRecords? {
        let database = container.privateCloudDatabase
        var devices: [DeviceRecord] = []
        var wrappedKeys: [WrappedKeyRecord] = []
        var token: CKServerChangeToken?
        var moreComing = true
        while moreComing {
            let modifications: [CKRecord.ID: Result<CKDatabase.RecordZoneChange.Modification, any Error>]
            do {
                (modifications, _, token, moreComing) = try await database.recordZoneChanges(inZoneWith: zone, since: token)
            } catch {
                let error = KeySharingError(error)
                guard error != .zoneMissing else { return nil }
                throw error
            }
            for case .success(let modification) in modifications.values {
                if let device = try? DeviceRecord(modification.record) {
                    devices.append(device)
                } else if let wrappedKey = try? WrappedKeyRecord(modification.record) {
                    wrappedKeys.append(wrappedKey)
                }
            }
        }
        // In a set order, as the change fetch gives them in none.
        return KeyRecords(
            devices: devices.sorted { $0.identifier < $1.identifier },
            wrappedKeys: wrappedKeys.sorted { $0.name < $1.name }
        )
    }

    /// Saves `records`, all or none.
    private static func save(_ records: KeyRecords) async throws(KeySharingError) {
        let saving = records.devices.map { $0.record(in: zone) } + records.wrappedKeys.map { $0.record(in: zone) }
        do {
            let results = try await container.privateCloudDatabase.modifyRecords(
                saving: saving,
                deleting: [],
                savePolicy: .allKeys,
                atomically: true
            )
            let errors = results.saveResults.values.compactMap { result -> (any Error)? in
                if case .failure(let error) = result { error } else { nil }
            }
            if let error = KeySharingError.mostTelling(errors) {
                throw error
            }
        } catch let error as KeySharingError {
            throw error
        } catch {
            throw KeySharingError(error)
        }
    }

    /// The app's iCloud container, which the entitlements name.
    private static var container: CKContainer {
        CKContainer(identifier: "iCloud.io.github.tyler-keith-thompson.migrainetracker")
    }

    /// The zone the keys are shared in.
    private static let zone = CKRecordZone.ID(zoneName: "Keys", ownerName: CKCurrentUserDefaultName)
}
