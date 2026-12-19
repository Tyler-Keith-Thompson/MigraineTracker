import Foundation

// One record type for every kind, with the kind sealed inside the payload: a kind a later version
// adds then needs no schema change in iCloud, this version keeps such a record, unread, rather than
// never seeing it, and nothing in the clear tells a migraine from a pressure reading.
/// A record as the person's private iCloud database holds it: an opaque name, the layout of its
/// envelope, the identifier of the key it is sealed under, and the sealed payload
/// (``SyncEnvelope``). Nothing else about it is in the clear.
package struct CloudRecord: Sendable, Hashable, Codable {
    /// The record's name: the store's random name for it.
    package let name: String
    /// The layout of its envelope, ``SyncEnvelope/layout`` for every record this version writes; a
    /// later version may raise it past what this one opens.
    package let layout: Int
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key the payload is sealed under.
    package let keyIdentifier: Data
    /// The record's kind, its layout, the hour it is filed in and the record as the store keeps
    /// it, sealed together.
    package let payload: Data

    /// A record as iCloud holds it.
    package init(name: String, layout: Int, keyIdentifier: Data, payload: Data) {
        self.name = name
        self.layout = layout
        self.keyIdentifier = keyIdentifier
        self.payload = payload
    }
}
