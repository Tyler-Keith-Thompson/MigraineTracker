import Foundation

// Apart from RecordSyncEngine, and generic over the engine, so what the events leave and when they
// are passed over can be tested without CloudKit, whose engine no test can make (it needs the app's
// iCloud entitlement).
/// What a sync engine's events left since the last call took them, and the engine they count from:
/// an event of any other engine, one stopped or replaced, is passed over.
package struct SyncEngineEvents<Engine: AnyObject> {
    /// The engine whose events count, or nil before one is made.
    package private(set) var engine: Engine?
    /// What the next send gives the engine, by record name.
    package var outgoing: [String: CloudRecord] = [:]
    /// The system fields of each record iCloud holds that this device learned, so a record
    /// sent again goes in its place rather than conflicting with it.
    package var systemFields: [String: Data] = [:]
    /// The names of the records saved since the last send took them.
    package var saved: [String] = []
    /// iCloud's version of each record it held another version of, since the last send took them.
    package var conflicts: [String: CloudRecord] = [:]
    /// Why the other records weren't saved, since the last send took them.
    package var failures: [RecordSyncError] = []
    private var fetched: [String: CloudRecord] = [:]
    /// The system fields iCloud gave since the last call took them, by record name.
    private var learnedSystemFields: [String: Data] = [:]
    /// The names of the records iCloud said it doesn't hold, since the last call took them.
    private var deletions: Set<String> = []
    private var zoneDeleted = false
    private var state: Data?
    private var accountChanged = false

    /// Nothing left yet, counting the events of `engine`.
    package init(engine: Engine? = nil) {
        self.engine = engine
    }

    /// Whether `engine` is the one whose events count.
    package func isCurrent(_ engine: Engine) -> Bool {
        self.engine === engine
    }

    /// Keeps `state` as where the sync stands, covering every record fetched so far.
    package mutating func stateUpdated(_ state: Data?, by engine: Engine) {
        guard isCurrent(engine) else { return }
        self.state = state
    }

    /// Forgets whatever came, which may be another account's, and fails the next call.
    package mutating func accountChanged(by engine: Engine) {
        guard isCurrent(engine) else { return }
        self = SyncEngineEvents(engine: engine)
        accountChanged = true
    }

    // The records fetched before the deletion were the old zone's: kept, each this device holds
    // would count as one iCloud holds, and never go to the zone made again.
    /// Notes that the zone was deleted, so nothing sent or fetched before is there any more.
    ///
    /// - Returns: Whether `engine` is the current one, which is then to make the zone again.
    package mutating func zoneDeleted(by engine: Engine) -> Bool {
        guard isCurrent(engine) else { return false }
        zoneDeleted = true
        fetched = [:]
        systemFields = [:]
        learnedSystemFields = [:]
        deletions = []
        return true
    }

    /// Gives the next send `records`, each carrying the system fields this device learned of it
    /// this launch or else those `known` gives, which the sync kept from an earlier launch.
    ///
    /// - Parameters:
    ///   - records: The records to send.
    ///   - known: The system fields kept between launches, by record name.
    package mutating func willSend(_ records: [CloudRecord], systemFields known: [String: Data]) {
        for record in records {
            outgoing[record.name] = record
            if systemFields[record.name] == nil {
                systemFields[record.name] = known[record.name]
            }
        }
    }

    /// Notes that iCloud now holds the record `name` as it was sent, with `systemFields`.
    ///
    /// - Parameters:
    ///   - name: The record's name.
    ///   - systemFields: The system fields of the version iCloud now holds.
    package mutating func saved(_ name: String, systemFields: Data) {
        learn(systemFields, of: name)
        outgoing[name] = nil
        saved.append(name)
    }

    /// Notes that iCloud holds another version of the record `name`: `record`, with
    /// `systemFields`, which a later send of it carries; both nil when CloudKit didn't say.
    ///
    /// - Parameters:
    ///   - name: The record's name.
    ///   - systemFields: The system fields of the version iCloud holds.
    ///   - record: The version iCloud holds, or nil when it isn't one of ours.
    package mutating func conflicted(_ name: String, systemFields: Data?, record: CloudRecord?) {
        outgoing[name] = nil
        guard let systemFields else { return }
        learn(systemFields, of: name)
        conflicts[name] = record
    }

    /// Notes that iCloud doesn't hold the record `name`, so its system fields are forgotten.
    package mutating func notHeld(_ name: String) {
        systemFields[name] = nil
        learnedSystemFields[name] = nil
        deletions.insert(name)
    }

    /// Notes that the engine fetched the deletion of each record named in `names`.
    ///
    /// - Parameters:
    ///   - names: The names of the records deleted from the zone.
    ///   - engine: The engine that fetched them.
    package mutating func fetchedDeletions(_ names: [String], by engine: Engine) {
        guard isCurrent(engine) else { return }
        for name in names {
            notHeld(name)
        }
    }

    /// Keeps `systemFields` as those of the version of `name` iCloud holds.
    private mutating func learn(_ systemFields: Data, of name: String) {
        self.systemFields[name] = systemFields
        learnedSystemFields[name] = systemFields
        deletions.remove(name)
    }

    /// A record iCloud holds, as the engine fetched it.
    package struct FetchedRecord: Sendable {
        /// The record's name.
        package var name: String
        /// The record's system fields, which a later save of it names.
        package var systemFields: Data
        /// The record, or nil when it isn't one of ours.
        package var record: CloudRecord?

        /// A fetched record.
        package init(name: String, systemFields: Data, record: CloudRecord?) {
            self.name = name
            self.systemFields = systemFields
            self.record = record
        }
    }

    /// Keeps each of `records` iCloud holds, with its system fields.
    ///
    /// - Parameters:
    ///   - records: The records fetched.
    ///   - engine: The engine that fetched them.
    package mutating func fetched(_ records: [FetchedRecord], by engine: Engine) {
        guard isCurrent(engine) else { return }
        for fetchedRecord in records {
            learn(fetchedRecord.systemFields, of: fetchedRecord.name)
            if let record = fetchedRecord.record {
                fetched[record.name] = record
            }
        }
    }

    /// What was fetched since the last call, with the state that covers it, taken out.
    ///
    /// - Throws: ``RecordSyncError/accountChanged`` when the account changed meanwhile.
    package mutating func takeFetched() throws(RecordSyncError) -> FetchedChanges {
        guard !accountChanged else { throw .accountChanged }
        defer {
            fetched = [:]
            learnedSystemFields = [:]
            deletions = []
            zoneDeleted = false
            state = nil
        }
        return FetchedChanges(
            records: fetched.keys.sorted().compactMap { fetched[$0] },
            zoneDeleted: zoneDeleted,
            state: state,
            systemFields: learnedSystemFields,
            deletions: deletions.sorted()
        )
    }

    /// What came of the send, with whatever was fetched meanwhile and the state that covers it,
    /// taken out.
    ///
    /// - Throws: ``RecordSyncError/accountChanged`` when the account changed meanwhile, or the
    ///   first failure when nothing was saved; what was fetched then stays for the next call.
    package mutating func takeSent() throws(RecordSyncError) -> SentChanges {
        guard !accountChanged else { throw .accountChanged }
        defer {
            saved = []
            conflicts = [:]
            failures = []
        }
        guard !saved.isEmpty || failures.isEmpty else {
            throw failures[0]
        }
        defer {
            fetched = [:]
            learnedSystemFields = [:]
            deletions = []
            zoneDeleted = false
            state = nil
        }
        return SentChanges(
            saved: saved,
            conflicts: conflicts.keys.sorted().compactMap { conflicts[$0] },
            failures: failures,
            fetched: fetched.keys.sorted().compactMap { fetched[$0] },
            zoneDeleted: zoneDeleted,
            state: state,
            systemFields: learnedSystemFields,
            deletions: deletions.sorted()
        )
    }
}
