import CloudKit
import Foundation
import os
import Synchronization

// The sync engine's delegate, and what its events leave for the next call to collect
// (SyncEngineEvents). CloudKit calls the delegate on its own queue, between and during the calls,
// so what it leaves is behind a Mutex: each event takes the lock for a few dictionary writes and
// never suspends under it, where an actor would add a hop to each of the thousands of records a
// first sync sends. An actor would be the pick once the delegate has to await something while it
// holds the state.
// The engine syncs on its own too (automaticallySync), as iCloud's pushes ask: what it fetches then
// waits here, with the state it left, for the next fetch or send to hand back together.
// The system fields it learns live here for the launch and go back with each call; the sync keeps
// the pain log's entries' between launches (SyncState.systemFields) and hands them to each send.
/// The CKSyncEngine the person's records sync through, made on the first call, and what its events
/// left since the last call.
final class RecordSyncEngine: CKSyncEngineDelegate, Sendable {
    private static let logger = Logger(subsystem: "CloudSync", category: "RecordSyncEngine")

    /// The app's iCloud container, which the entitlements name.
    static var container: CKContainer {
        CKContainer(identifier: "iCloud.io.github.tyler-keith-thompson.migrainetracker")
    }

    /// The zone the records sync in: the private database's, apart from the keys' zone.
    static let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)

    private let collected = Mutex(SyncEngineEvents<CKSyncEngine>())

    /// What changed in the zone since the engine's state, made from `state` when there is no
    /// engine yet.
    func fetchChanges(from state: Data?) async throws(RecordSyncError) -> FetchedChanges {
        let engine = try engine(from: state)
        do {
            try await engine.fetchChanges()
        } catch {
            throw Self.reported(error, by: .fetch)
        }
        return try collected.withLock { collected throws(RecordSyncError) in try collected.takeFetched() }
    }

    /// Sends `records`, each with the system fields learned since launch or else those
    /// `systemFields` gives, made from `state` when there is no engine yet.
    func send(_ records: [CloudRecord], systemFields: [String: Data], from state: Data?) async throws(RecordSyncError) -> SentChanges {
        let engine = try engine(from: state)
        collected.withLock { $0.willSend(records, systemFields: systemFields) }
        engine.state.add(pendingRecordZoneChanges: records.map { .saveRecord(CKRecord.ID(recordName: $0.name, zoneID: Self.zone)) })
        do {
            try await engine.sendChanges()
        } catch {
            throw Self.reported(error, by: .send)
        }
        return try collected.withLock { collected throws(RecordSyncError) in try collected.takeSent() }
    }

    /// Stops the engine and forgets what it left.
    func stop() async {
        let engine = collected.withLock { collected in
            let engine = collected.engine
            collected = SyncEngineEvents()
            return engine
        }
        await engine?.cancelOperations()
    }

    /// The engine, made from `state` when there is none yet.
    private func engine(from state: Data?) throws(RecordSyncError) -> CKSyncEngine {
        try collected.withLock { collected throws(RecordSyncError) in
            if let engine = collected.engine {
                return engine
            }
            let serialization = state.flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
            var configuration = CKSyncEngine.Configuration(
                database: Self.container.privateCloudDatabase,
                stateSerialization: serialization,
                delegate: self
            )
            configuration.automaticallySync = true
            let engine = CKSyncEngine(configuration)
            if serialization == nil {
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
            }
            collected = SyncEngineEvents(engine: engine)
            return engine
        }
    }

    // Every event says which engine sent it: one stopped, or replaced after a change of account,
    // may still deliver what it had under way, which counts for nothing now.
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            let state = try? JSONEncoder().encode(update.stateSerialization)
            collected.withLock { $0.stateUpdated(state, by: syncEngine) }
        case .accountChange(let change):
            if case .signIn = change.changeType {
                return
            }
            // Whatever came, and whatever the engine holds, may be another account's.
            Self.logger.notice("The iCloud account changed")
            collected.withLock { $0.accountChanged(by: syncEngine) }
        case .fetchedDatabaseChanges(let changes):
            guard changes.deletions.contains(where: { $0.zoneID == Self.zone }) else { return }
            if collected.withLock({ $0.zoneDeleted(by: syncEngine) }) {
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
            }
        case .fetchedRecordZoneChanges(let changes):
            let records = changes.modifications.map(\.record).map { record in
                SyncEngineEvents<CKSyncEngine>.FetchedRecord(
                    name: record.recordID.recordName,
                    systemFields: record.systemFields,
                    record: CloudRecord(record)
                )
            }
            let deleted = changes.deletions.map(\.recordID).filter { $0.zoneID == Self.zone }.map(\.recordName)
            collected.withLock { collected in
                collected.fetched(records, by: syncEngine)
                collected.fetchedDeletions(deleted, by: syncEngine)
            }
        case .sentRecordZoneChanges(let changes):
            sent(changes, syncEngine: syncEngine)
        default:
            break
        }
    }

    // A record iCloud holds another version of comes back as a conflict, with that version, whose
    // system fields a later send carries; a record of a zone that went is sent again once the zone
    // is made again; every other failure is told once, and the record goes again on a later pass,
    // as it is still unsynced in its store.
    private func sent(_ changes: CKSyncEngine.Event.SentRecordZoneChanges, syncEngine: CKSyncEngine) {
        var retry: [CKRecord.ID] = []
        var failed: [any Error] = []
        collected.withLock { collected in
            guard collected.isCurrent(syncEngine) else { return }
            for record in changes.savedRecords {
                collected.saved(record.recordID.recordName, systemFields: record.systemFields)
            }
            for failure in changes.failedRecordSaves {
                let name = failure.record.recordID.recordName
                switch failure.error.code {
                case .serverRecordChanged:
                    let server = failure.error.serverRecord
                    collected.conflicted(name, systemFields: server?.systemFields, record: server.flatMap { CloudRecord($0) })
                case .zoneNotFound, .userDeletedZone:
                    collected.systemFields = [:]
                    retry.append(failure.record.recordID)
                case .unknownItem:
                    collected.notHeld(name)
                    retry.append(failure.record.recordID)
                default:
                    collected.outgoing[name] = nil
                    collected.failures.append(RecordSyncError(failure.error))
                    failed.append(failure.error)
                }
            }
        }
        // One line for the batch, its records' codes counted, rather than one a record: a batch
        // holds up to 400.
        if !failed.isEmpty {
            Self.logger.notice("Records failed to send: \(CloudKitErrorDescription(items: failed), privacy: .public)")
        }
        if !retry.isEmpty {
            syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
            syncEngine.state.add(pendingRecordZoneChanges: retry.map { .saveRecord($0) })
        }
    }

    /// A call to the engine, as a log line names it.
    enum Call: String {
        case accountStatus = "Reading the iCloud account"
        case fetch = "Fetching changes"
        case send = "Sending changes"
    }

    // At notice, which remote logging sends, and public: the description holds CloudKit's codes,
    // names and counts alone. A cancellation is no failure, so it goes unlogged.
    /// What `error`, which `call` threw, means to the sync, logged unless it is a cancellation.
    static func reported(_ error: any Error, by call: Call) -> RecordSyncError {
        let meaning = RecordSyncError(error)
        if meaning != .cancelled {
            let codes = CloudKitErrorDescription(error)
            logger.notice("\(call.rawValue, privacy: .public) failed: \(String(describing: meaning), privacy: .public) (\(codes, privacy: .public))")
        }
        return meaning
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard collected.withLock({ $0.isCurrent(syncEngine) }) else { return nil }
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { [weak self] recordID in
            guard let self else { return nil }
            let found = collected.withLock { collected in
                collected.outgoing[recordID.recordName].map { ($0, collected.systemFields[recordID.recordName]) }
            }
            guard let (record, systemFields) = found else {
                // Nothing to send under that name any more: the engine forgets it.
                syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
                return nil
            }
            return record.record(in: Self.zone, systemFields: systemFields)
        }
    }
}

extension CKRecord {
    /// The record's system fields alone, which a record of the same name made later carries to
    /// go in this one's place.
    fileprivate var systemFields: Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }
}
