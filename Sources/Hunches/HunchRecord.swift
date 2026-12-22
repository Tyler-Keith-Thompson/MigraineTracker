import Foundation

/// One record of the hunches as it travels between the person's devices: the hunch sealed as the
/// store keeps it, never opened on the way.
///
/// What it holds stays sealed under the data key the record names.
public struct HunchRecord: Sendable, Hashable {
    /// The layout of the newest hunches this version seals; a record from a device that seals a
    /// later one may hold a hunch this version can't read.
    public static let layout = 1

    /// The record's name, the same on every device that holds it: random, and naming nothing about
    /// the hunch.
    public let name: String
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key the hunch is sealed under.
    public let keyIdentifier: Data
    /// The hunch, or its tombstone, sealed.
    public let sealed: Data

    /// A record as the store keeps it.
    ///
    /// - Parameters:
    ///   - name: The record's name.
    ///   - keyIdentifier: The identifier of the key it is sealed under.
    ///   - sealed: What it holds, sealed.
    public init(name: String, keyIdentifier: Data, sealed: Data) {
        self.name = name
        self.keyIdentifier = keyIdentifier
        self.sealed = sealed
    }
}
