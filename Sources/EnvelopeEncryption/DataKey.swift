import CryptoKit
import Foundation

// AES-256-GCM: a 256-bit key keeps about 128 bits of strength against Grover's algorithm, so the
// data it seals stays safe once quantum computers can break the public-key half. The nonce is a
// random 96 bits per message; at the app's rate of a reading a minute at most (D10) a nonce
// collision under one key stays far below GCM's 2^-32 bound for the life of the app.
/// The 256-bit key health records are sealed with, by AES-256-GCM.
///
/// Two keys are equal when their bytes are.
public struct DataKey: Sendable, Equatable {
    /// The key's bytes.
    let symmetricKey: SymmetricKey

    /// A new key, from the system's secure random source.
    public init() {
        symmetricKey = SymmetricKey(size: .bits256)
    }

    /// The key whose bytes are `symmetricKey`'s.
    init(_ symmetricKey: SymmetricKey) {
        self.symmetricKey = symmetricKey
    }

    // A key check value: an HMAC of a fixed label under the key, rather than a hash of the key's
    // bytes, so nothing else that hashes or MACs with the key can produce it.
    /// A 16-byte name for the key that reveals nothing of it, the same for equal keys: kept beside
    /// what the key sealed, to tell a message sealed under another key from one changed since.
    public var identifier: Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data.identifierLabel, using: symmetricKey).prefix(16))
    }

    /// `message` sealed under this key, bound to `authenticatedData`.
    ///
    /// - Parameters:
    ///   - message: The bytes to keep secret.
    ///   - authenticatedData: Bytes kept in the clear that the sealed message is bound to: it opens
    ///     only with the same ones.
    /// - Returns: The nonce, the ciphertext and the tag, in that order.
    /// - Throws: ``SealingError/cannotSeal`` when AES-GCM refuses the message.
    public func seal(_ message: Data, authenticating authenticatedData: Data) throws(SealingError) -> Data {
        // `combined` is nil only for a nonce of a size other than 12 bytes, which the random
        // nonce never is; the guard keeps that a thrown error rather than a trap.
        guard let combined = try? AES.GCM.seal(message, using: symmetricKey, authenticating: authenticatedData).combined else {
            throw .cannotSeal
        }
        return combined
    }

    /// The message `sealed` holds, checked against `authenticatedData`.
    ///
    /// - Parameters:
    ///   - sealed: What ``seal(_:authenticating:)`` returned.
    ///   - authenticatedData: The bytes the message was sealed bound to.
    /// - Returns: The message.
    /// - Throws: ``SealingError/cannotOpen`` when `sealed` was sealed under another key or with
    ///   other authenticated data, was changed since, or isn't a sealed message at all.
    public func open(_ sealed: Data, authenticating authenticatedData: Data) throws(SealingError) -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: symmetricKey, authenticating: authenticatedData)
        } catch {
            throw .cannotOpen
        }
    }
}

extension Data {
    /// What a key's identifier is the HMAC of.
    fileprivate static let identifierLabel = Data("EnvelopeEncryption data key identifier".utf8)
}
