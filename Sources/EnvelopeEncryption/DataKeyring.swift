import Foundation

// Several keys rather than one: two of the person's devices that each start with no network can
// each make a key, and once they share, every record either sealed must still open. The key new
// records are sealed under is the one with the smallest identifier, so every device that holds the
// same keys picks the same one, whatever order they arrived in, without asking another device.
// Rejected: sealing every record again under one winning key, which is slow over a long history
// and races the records arriving from the other device meanwhile.
/// The data keys this device holds, by identifier, and the one new records are sealed under.
package struct DataKeyring: Sendable, Equatable {
    /// Each key held, by its ``DataKey/identifier``.
    private let keys: [Data: DataKey]

    /// The key new records are sealed under: the held key whose identifier comes first, byte by
    /// byte.
    package let current: DataKey

    /// A keyring of `keys`, each once however often it is given.
    ///
    /// - Parameter keys: The keys held, in any order.
    /// - Throws: ``DataKeyError/missing`` when `keys` is empty.
    package init(_ keys: some Sequence<DataKey>) throws(DataKeyError) {
        let byIdentifier = Dictionary(keys.map { ($0.identifier, $0) }) { first, _ in first }
        guard let current = byIdentifier.values.min(by: { $0.identifier.lexicographicallyPrecedes($1.identifier) }) else {
            throw .missing
        }
        self.keys = byIdentifier
        self.current = current
    }

    /// The held key whose ``DataKey/identifier`` is `identifier`, or nil when none is.
    package func key(identifiedBy identifier: Data) -> DataKey? {
        keys[identifier]
    }

    /// Every key held, in the order of their identifiers.
    package var all: [DataKey] {
        keys.values.sorted { $0.identifier.lexicographicallyPrecedes($1.identifier) }
    }
}
