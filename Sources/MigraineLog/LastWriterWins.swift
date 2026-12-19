import Foundation

/// What decides which of two versions of one entry the person's devices keep: whether it is a
/// tombstone, when it was last changed, and what it holds.
package struct EntryVersion: Sendable, Hashable {
    /// When the person last changed the entry, in seconds since 2001, or nil for one sealed before
    /// entries were synced.
    package let modified: Double?
    /// Whether the version is the tombstone of a deleted entry.
    package let isDeleted: Bool
    /// The version's plaintext, as it is sealed.
    package let plaintext: Data

    /// A version as given.
    package init(modified: Double?, isDeleted: Bool, plaintext: Data) {
        self.modified = modified
        self.isDeleted = isDeleted
        self.plaintext = plaintext
    }
}

// A last-writer-wins register per entry, by the time the person changed it on their device: the
// clocks of two devices can disagree, but a person rarely edits one entry on two devices within the
// skew, and nothing better is known without a server's word. A tombstone wins over any edit, so a
// deleted entry never comes back, whatever either clock said. Equal times fall to the plaintext's
// bytes, which every device compares alike, so two devices settle on one version without asking.
// Rejected: the server's modification time, which CloudKit sets when a record arrives, not when the
// person changed it, so a device that was offline would lose edits made before another's.
/// The rule that picks which of two versions of an entry stays: a tombstone over an entry, then the
/// later change, then the plaintext that sorts later byte by byte.
package enum LastWriterWins {
    /// Whether `remote` takes the place of `local`; false when they are the same version.
    ///
    /// - Complexity: O(*n*) for plaintexts of *n* bytes.
    package static func prefers(_ remote: EntryVersion, over local: EntryVersion) -> Bool {
        if remote.isDeleted != local.isDeleted { return remote.isDeleted }
        let remoteTime = remote.modified ?? -.infinity
        let localTime = local.modified ?? -.infinity
        if remoteTime.isTotallyOrdered(belowOrEqualTo: localTime) != localTime.isTotallyOrdered(belowOrEqualTo: remoteTime) {
            return localTime.isTotallyOrdered(belowOrEqualTo: remoteTime)
        }
        return local.plaintext.lexicographicallyPrecedes(remote.plaintext)
    }
}
