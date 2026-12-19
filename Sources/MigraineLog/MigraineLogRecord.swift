import Foundation

/// One record of the migraine log as it travels between the person's devices: the entry sealed as
/// the store keeps it, never opened on the way.
///
/// What it holds stays sealed under the data key the record names; the hour it is filed in is needed
/// to open it, so whatever carries the record seals the hour too.
public struct MigraineLogRecord: Sendable, Hashable {
    /// The layout of the newest entries this version seals; a record from a device that seals a
    /// later one may hold an entry this version can't read.
    public static let layout = 4

    /// The record's name, the same on every device that holds it: random, and naming nothing about
    /// the entry.
    public let name: String
    /// The hours from 1970 to when the entry started, rounded down, which the entry is sealed bound
    /// to.
    public let hour: Int
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key the entry is sealed under.
    public let keyIdentifier: Data
    /// The entry, or its tombstone, sealed.
    public let sealed: Data

    /// A record as the store keeps it.
    ///
    /// - Parameters:
    ///   - name: The record's name.
    ///   - hour: The hour it is filed in.
    ///   - keyIdentifier: The identifier of the key it is sealed under.
    ///   - sealed: What it holds, sealed.
    public init(name: String, hour: Int, keyIdentifier: Data, sealed: Data) {
        self.name = name
        self.hour = hour
        self.keyIdentifier = keyIdentifier
        self.sealed = sealed
    }
}
