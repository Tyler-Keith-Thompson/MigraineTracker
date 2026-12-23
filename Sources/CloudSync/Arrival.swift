import Foundation

/// What a fetch or a send brought to take in, with the state that covers it.
struct Arrival: Sendable {
    /// The records iCloud holds that came: fetched, or iCloud's version of an entry or a hunch sent.
    let records: [CloudRecord]
    /// Whether the zone was found deleted.
    let zoneDeleted: Bool
    /// Where the engine stands after it, or nil when that didn't change.
    let engineState: Data?
    /// The system fields iCloud gave, by record name.
    let systemFields: [String: Data]
    /// The names of the records iCloud said it doesn't hold.
    let deletions: [String]
    /// The names of the pain log's entries and the hunches the send gave.
    let sentChangingNames: Set<String>

    /// What `fetched` brought.
    init(_ fetched: FetchedChanges) {
        records = fetched.records
        zoneDeleted = fetched.zoneDeleted
        engineState = fetched.state
        systemFields = fetched.systemFields
        deletions = fetched.deletions
        sentChangingNames = []
    }

    /// What `sent` brought: what was fetched meanwhile, and `changeConflicts`, iCloud's version of
    /// each of the entries and hunches named in `sentChangingNames` it held another version of.
    init(_ sent: SentChanges, changeConflicts: [CloudRecord], sentChangingNames: Set<String>) {
        records = sent.fetched + changeConflicts
        zoneDeleted = sent.zoneDeleted
        engineState = sent.state
        systemFields = sent.systemFields
        deletions = sent.deletions
        self.sentChangingNames = sentChangingNames
    }
}
