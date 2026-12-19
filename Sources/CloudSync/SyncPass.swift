import EnvelopeEncryption
import Foundation
import MigraineLog
import os
import PressureHistory

// The adapter between the stores' records and iCloud's, in the module that imports both, so
// neither store knows of CloudKit nor of the other.
/// One pass of the sync: the account, what changed in iCloud, kept, then what changed here, sent.
struct SyncPass: Sendable {
    private static let logger = Logger(subsystem: "CloudSync", category: "SyncPass")

    // As many records as CloudKit takes in one request.
    /// The most records one round of a send reads from each store.
    static let batchSize = 400

    let recordSync: RecordSync
    let stateStore: SyncStateStore
    let dataKeyStore: DataKeyStore
    let history: PressureHistoryStore
    let log: MigraineLogStore

    /// Turns syncing on, with the account signed in now, and runs a pass; or off, forgetting the
    /// account.
    func setEnabled(_ enabled: Bool) async throws -> SyncStatus {
        var state = (try? read()) ?? SyncState()
        // On again forgets the account as off does: the account signed in now is taken, which
        // is the person's explicit word to merge this device's records with it. Taking it starts
        // the engine's state and the inbox again, and a pass while off stops at the switch.
        state.account = nil
        state.enabled = enabled
        try await recordSync.stop().execute()
        do {
            try write(state)
        } catch {
            return .notSyncing(.unavailable)
        }
        return try await run()
    }

    /// Runs a pass, and once more when the iCloud account changed under it.
    func run() async throws -> SyncStatus {
        try await run(afterAccountChange: false)
    }

    private func run(afterAccountChange: Bool) async throws -> SyncStatus {
        var state: SyncState
        do {
            state = try read()
        } catch {
            return .notSyncing(.unavailable)
        }
        guard state.enabled else { return .off }
        guard let keys = try? dataKeyStore.dataKeys(), !keys.isEmpty else { return .waitingForKey }
        do {
            return try await sync(&state)
        } catch RecordSyncError.accountChanged {
            // What the pass fetched may be another account's: forgotten, and the next pass
            // starts again from the account.
            try await recordSync.stop().execute()
            state.engineState = nil
            state.inbox = []
            try? write(state)
            return afterAccountChange ? .notSyncing(.unavailable) : try await run(afterAccountChange: true)
        } catch let error as RecordSyncError {
            return try Self.status(for: error)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Self.logger.notice("A pass stopped: \(String(describing: error), privacy: .public)")
            return .notSyncing(.unavailable)
        }
    }

    private func sync(_ state: inout SyncState) async throws -> SyncStatus {
        let identifier: String
        switch try await recordSync.account().execute() {
        case .noAccount:
            return .noAccount
        case .restricted:
            return .notSyncing(.restricted)
        case .temporarilyUnavailable:
            return .notSyncing(.unavailable)
        case .available(let account):
            identifier = account
        }
        if let synced = state.account, synced != identifier {
            // Never merged into another account's records unasked: Settings' switch, off and
            // on, takes the account signed in now.
            try await recordSync.stop().execute()
            return .notSyncing(.otherAccount)
        }
        if state.account == nil {
            // An account that may never have held this device's records: every one goes to it.
            try await history.markAllUnsynced().execute()
            try await log.markAllUnsynced().execute()
            state.account = identifier
            state.engineState = nil
            state.inbox = []
            try write(state)
        }

        let fetched = try await recordSync.fetchChanges(from: state.engineState).execute()
        try await takeIn(fetched.records, zoneDeleted: fetched.zoneDeleted, engineState: fetched.state, into: &state)
        state.inbox = try await keep(state.inbox)
        try write(state)

        try await send(&state)
        return .syncing
    }

    // The engine's state says what it has fetched, so it is written only with what it covers: the
    // records join the inbox in the same write, before any store is asked to keep them, and a
    // deleted zone has every record marked unsynced first. A pass cut short then finds the records
    // in the inbox, or fetches them again from the state before, and the engine fetches nothing
    // twice.
    /// Takes in what the engine fetched, with the state that covers it.
    private func takeIn(_ records: [CloudRecord], zoneDeleted: Bool, engineState: Data?, into state: inout SyncState) async throws {
        if zoneDeleted {
            try await history.markAllUnsynced().execute()
            try await log.markAllUnsynced().execute()
        }
        state.inbox = Self.merged(state.inbox, records)
        state.engineState = engineState ?? state.engineState
        try write(state)
    }

    /// Keeps each of `records` this version reads and whose key the device holds in its store,
    /// and gives back the rest: in an envelope, or of a kind or layout, a later version writes, or
    /// under a key the device doesn't hold yet. A record whose payload doesn't open under a key the device holds is
    /// dropped: no later pass would open it either.
    private func keep(_ records: [CloudRecord]) async throws -> [CloudRecord] {
        var waiting: [CloudRecord] = []
        var readings: [PressureHistoryRecord] = []
        var entries: [MigraineLogRecord] = []
        for record in records {
            guard record.layout <= SyncEnvelope.layout, let dataKey = try? dataKeyStore.dataKey(identifiedBy: record.keyIdentifier) else {
                waiting.append(record)
                continue
            }
            guard let opened = try? SyncEnvelope.open(record, with: dataKey) else {
                Self.logger.error("A record that didn't open was dropped")
                continue
            }
            guard let kind = RecordKind.reads(opened) else {
                waiting.append(record)
                continue
            }
            switch kind {
            case .reading, .hourly:
                readings.append(PressureHistoryRecord(
                    name: record.name,
                    kind: kind == .reading ? .reading : .hourly,
                    hour: opened.hour,
                    keyIdentifier: record.keyIdentifier,
                    sealed: opened.sealed
                ))
            case .entry:
                entries.append(MigraineLogRecord(name: record.name, hour: opened.hour, keyIdentifier: record.keyIdentifier, sealed: opened.sealed))
            }
        }
        if !readings.isEmpty {
            try await history.receive(readings).execute()
        }
        if !entries.isEmpty {
            try await log.receive(entries).execute()
        }
        return waiting
    }

    /// Sends what the stores hold that iCloud doesn't, in rounds, until nothing is left or a
    /// round saves nothing.
    private func send(_ state: inout SyncState) async throws {
        var retriedConflicts = false
        while true {
            try Task.checkCancellation()
            // Entries first: a handful against a history of thousands of readings.
            let entries = try await log.unsyncedRecords(limit: Self.batchSize).execute()
            let readings = try await history.unsyncedRecords(limit: Self.batchSize - entries.count).execute()
            guard !entries.isEmpty || !readings.isEmpty else { return }
            let outgoing = try entries.map(cloudRecord) + readings.map(cloudRecord)

            let sent = try await recordSync.send(outgoing, from: state.engineState).execute()
            try await takeIn(sent.fetched, zoneDeleted: sent.zoneDeleted, engineState: sent.state, into: &state)
            if !sent.fetched.isEmpty {
                state.inbox = try await keep(state.inbox)
                try write(state)
            }
            // A reading or summary never changes once kept, so iCloud holding one by its name
            // holds this one. With the zone found deleted meanwhile, nothing is marked: what was
            // saved may have gone with it, and everything goes again.
            let entryNames = Set(entries.map(\.name))
            let held = sent.zoneDeleted ? [] : Set(sent.saved).union(sent.conflicts.map(\.name).filter { !entryNames.contains($0) })
            try await log.markSynced(entries.filter { held.contains($0.name) }).execute()
            try await history.markSynced(readings.filter { held.contains($0.name) }).execute()
            // Another device's version of an entry: the one changed last is kept here, and when
            // it is this device's, it goes again in the next round, in place of iCloud's.
            let entryConflicts = sent.conflicts.filter { entryNames.contains($0.name) }
            let waiting = try await keep(entryConflicts)
            if !waiting.isEmpty {
                state.inbox = Self.merged(state.inbox, waiting)
                try write(state)
            }
            if let failure = sent.failures.first {
                throw failure
            }
            if held.isEmpty {
                guard !entryConflicts.isEmpty, !retriedConflicts else { return }
                retriedConflicts = true
            }
        }
    }

    /// The entry's record as iCloud holds it.
    private func cloudRecord(_ entry: MigraineLogRecord) throws -> CloudRecord {
        try cloudRecord(name: entry.name, kind: .entry, hour: entry.hour, keyIdentifier: entry.keyIdentifier, sealed: entry.sealed)
    }

    /// The reading's or summary's record as iCloud holds it.
    private func cloudRecord(_ reading: PressureHistoryRecord) throws -> CloudRecord {
        try cloudRecord(
            name: reading.name,
            kind: RecordKind(reading.kind),
            hour: reading.hour,
            keyIdentifier: reading.keyIdentifier,
            sealed: reading.sealed
        )
    }

    private func cloudRecord(name: String, kind: RecordKind, hour: Int, keyIdentifier: Data, sealed: Data) throws -> CloudRecord {
        let dataKey = try dataKeyStore.dataKey(identifiedBy: keyIdentifier)
        let payload = try SyncEnvelope.seal(sealed, kind: kind, hour: hour, name: name, with: dataKey)
        return CloudRecord(name: name, layout: SyncEnvelope.layout, keyIdentifier: keyIdentifier, payload: payload)
    }

    /// `inbox` with each of `arrived` in place of the one of its name.
    private static func merged(_ inbox: [CloudRecord], _ arrived: [CloudRecord]) -> [CloudRecord] {
        var byName = Dictionary(inbox.map { ($0.name, $0) }) { _, last in last }
        for record in arrived {
            byName[record.name] = record
        }
        return byName.keys.sorted().compactMap { byName[$0] }
    }

    /// What `error` means to the person.
    private static func status(for error: RecordSyncError) throws -> SyncStatus {
        switch error {
        case .networkFailure: .notSyncing(.offline)
        case .quotaExceeded: .notSyncing(.iCloudFull)
        case .notAuthenticated: .noAccount
        case .accountTemporarilyUnavailable, .accountChanged, .failure: .notSyncing(.unavailable)
        case .cancelled: throw CancellationError()
        }
    }

    private func read() throws -> SyncState {
        guard let data = try stateStore.read() else { return SyncState() }
        do {
            return try PropertyListDecoder().decode(SyncState.self, from: data)
        } catch {
            // Damaged: started again, which takes the account signed in now.
            Self.logger.error("The sync's state didn't decode, so it starts again")
            return SyncState()
        }
    }

    private func write(_ state: SyncState) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try stateStore.write(try encoder.encode(state))
    }
}
