import Foundation

// The device and the key are bound into the envelope as HPKE's authenticated data, besides being
// fields of the record: an envelope copied into another device's record, or relabelled as another
// key, fails to open rather than handing over a key under a false name.
/// A data key in an envelope for one of the person's devices, as iCloud holds it: one record for
/// each key and device.
package struct WrappedKeyRecord: Sendable, Hashable {
    /// The ``DeviceRecord/identifier`` of the device the envelope is sealed to.
    package let device: String
    /// The ``/EnvelopeEncryption/DataKey/identifier`` of the key it holds.
    package let keyIdentifier: Data
    /// The envelope, from ``/EnvelopeEncryption/DataKey/envelope(to:authenticating:)``.
    package let envelope: Data

    /// A record as iCloud holds it.
    package init(device: String, keyIdentifier: Data, envelope: Data) {
        self.device = device
        self.keyIdentifier = keyIdentifier
        self.envelope = envelope
    }

    /// The record's name: the device's identifier, a dot, and the key's identifier in lowercase
    /// hex, so each key has one record for each device.
    package var name: String {
        device + "." + keyIdentifier.map { String(format: "%02x", $0) }.joined()
    }

    /// What the envelope is sealed bound to: the device's identifier in UTF-8, then the key's
    /// identifier.
    package var authenticatedData: Data {
        Self.authenticatedData(device: device, keyIdentifier: keyIdentifier)
    }

    // The key's identifier is a fixed 16 bytes at the end, so no two pairs give the same bytes.
    /// What an envelope of the key identified by `keyIdentifier`, for `device`, is sealed bound to.
    package static func authenticatedData(device: String, keyIdentifier: Data) -> Data {
        Data(device.utf8) + keyIdentifier
    }
}
