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

    /// The state of a device that has never synced: on, with no account yet.
    package init() {}
}
