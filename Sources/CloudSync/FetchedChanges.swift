import Foundation

/// What changed in the zone since the state a fetch started from.
package struct FetchedChanges: Sendable, Hashable {
    /// Each record changed, as iCloud holds it now; a record changed twice comes once.
    package let records: [CloudRecord]
    /// Whether the zone was deleted, as when the person deletes the app's iCloud data: nothing the
    /// device sent before is there any more.
    package let zoneDeleted: Bool
    /// Where the next fetch picks up from, to keep only once the records are kept: nil when the
    /// state didn't change.
    package let state: Data?
    /// The system fields iCloud gave of each record it holds, fetched or saved since the last
    /// call, by record name: what a later send of the record carries to go in that version's place.
    package let systemFields: [String: Data]
    /// The names of the records iCloud no longer holds, found since the last call.
    package let deletions: [String]

    /// The changes given.
    package init(records: [CloudRecord], zoneDeleted: Bool, state: Data?, systemFields: [String: Data] = [:], deletions: [String] = []) {
        self.records = records
        self.zoneDeleted = zoneDeleted
        self.state = state
        self.systemFields = systemFields
        self.deletions = deletions
    }
}

// What the engine fetched on its own meanwhile comes back with a send too, beside the state: the
// state covers it, so the two are kept together or not at all.
/// What came of sending records, and what the engine fetched meanwhile.
package struct SentChanges: Sendable, Hashable {
    /// The names of the records iCloud now holds as they were sent.
    package let saved: [String]
    /// The version iCloud holds of each record it held another version of: sending it again after
    /// this goes in that version's place.
    package let conflicts: [CloudRecord]
    /// Why the other records weren't saved, each once; they go again with a later send.
    package let failures: [RecordSyncError]
    /// Each record the engine fetched on its own since the last call, as iCloud holds it now.
    package let fetched: [CloudRecord]
    /// Whether the engine found meanwhile that the zone was deleted.
    package let zoneDeleted: Bool
    /// Where the sync stands after the send, covering ``fetched``: nil when the state didn't
    /// change.
    package let state: Data?
    /// The system fields iCloud gave of each record it holds, saved, answered with another version
    /// or fetched since the last call, by record name.
    package let systemFields: [String: Data]
    /// The names of the records iCloud no longer holds, found since the last call.
    package let deletions: [String]

    /// The outcome given.
    package init(
        saved: [String],
        conflicts: [CloudRecord],
        failures: [RecordSyncError],
        fetched: [CloudRecord] = [],
        zoneDeleted: Bool = false,
        state: Data?,
        systemFields: [String: Data] = [:],
        deletions: [String] = []
    ) {
        self.saved = saved
        self.conflicts = conflicts
        self.failures = failures
        self.fetched = fetched
        self.zoneDeleted = zoneDeleted
        self.state = state
        self.systemFields = systemFields
        self.deletions = deletions
    }
}
