import CryptoKit
import Foundation

// Named by a hash of its public key rather than by a random identifier kept beside the key: the
// name can't outlive the key or point at another one, and a device needs no second Keychain item
// to remember who it is. A record whose name isn't its key's hash was written by something other
// than the app, and no key is wrapped to it.
/// One of the person's devices as it publishes itself in iCloud: the X-Wing public key another
/// device seals a data key to.
package struct DeviceRecord: Sendable, Hashable {
    /// The record's name: the first 16 bytes of the SHA-256 of ``publicKey``, in lowercase hex.
    package let identifier: String
    /// The device's X-Wing public key.
    package let publicKey: Data
    /// What kind of device it is, as ``DeviceKind`` names it; another version may name others.
    package let kind: String
    /// When the device first published itself.
    package let firstSeen: Date

    /// A record as iCloud holds it.
    package init(identifier: String, publicKey: Data, kind: String, firstSeen: Date) {
        self.identifier = identifier
        self.publicKey = publicKey
        self.kind = kind
        self.firstSeen = firstSeen
    }

    /// The record of the device whose X-Wing public key is `publicKey`, named after it.
    package init(publicKey: Data, kind: DeviceKind, firstSeen: Date) {
        self.init(identifier: Self.identifier(of: publicKey), publicKey: publicKey, kind: kind.rawValue, firstSeen: firstSeen)
    }

    /// Whether the record is named after its own public key, as the app names one.
    package var isNamedAfterItsKey: Bool {
        identifier == Self.identifier(of: publicKey)
    }

    /// The name of the device whose X-Wing public key is `publicKey`.
    package static func identifier(of publicKey: Data) -> String {
        SHA256.hash(data: publicKey).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
