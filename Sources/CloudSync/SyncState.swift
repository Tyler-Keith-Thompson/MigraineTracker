import Foundation

/// What the sync keeps between launches.
package struct SyncState: Codable, Equatable, Sendable {
    /// Whether the person wants their devices synced.
    package var enabled = true
    /// The iCloud account the device syncs with, or nil before the first pass with one.
    package var account: String?
    /// Where the sync engine stands in that account's zone.
    package var engineState: Data?
    /// Records fetched and not yet kept in a store: under a key the device doesn't hold yet, of a
    /// kind or layout a later version writes, or waiting for a store that couldn't be written.
    package var inbox: [CloudRecord] = []
    // Only the pain log's entries: an entry changes, and its first send after a relaunch would
    // otherwise go without iCloud's change tag, come back as a conflict and go again. A reading or
    // summary never changes once kept, and one iCloud already holds counts as sent, so their system
    // fields would cost a few hundred bytes for a reading a minute and save nothing. CloudKit's
    // system fields hold the record's random name, its zone, its type, its change tag, iCloud's
    // timestamps and the account's opaque identifier in this container, none of the health data,
    // all of which iCloud shows of the record anyway and the engine's state beside them names too,
    // so they sit in the same file, complete until first unlock and out of backups.
    /// The system fields of the version iCloud holds of each of the pain log's entries this device
    /// sent or took in, by record name, as `CKRecord` encodes them.
    package var systemFields: [String: Data] = [:]

    /// The state of a device that has never synced: on, with no account yet.
    package init() {}

    // Each field read only when present, so a file written before a field existed reads with that
    // field's default rather than failing whole, which would start the sync again from the
    // account and send everything.
    /// The state `decoder` holds, each field missing from it at its default.
    ///
    /// - Throws: `DecodingError` when a field present can't be read.
    package init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        account = try container.decodeIfPresent(String.self, forKey: .account)
        engineState = try container.decodeIfPresent(Data.self, forKey: .engineState)
        inbox = try container.decodeIfPresent([CloudRecord].self, forKey: .inbox) ?? []
        systemFields = try container.decodeIfPresent([String: Data].self, forKey: .systemFields) ?? [:]
    }
}
