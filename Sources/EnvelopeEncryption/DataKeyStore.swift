import CryptoKit
import DependencyInjection
import Foundation
import Mockable

/// Where the data key lives: in the Keychain, wrapped to this device's key, never in the clear.
@Mockable
public protocol DataKeyStore: Sendable {
    /// The data key kept earlier by ``makeDataKey()``.
    ///
    /// - Returns: The key, unwrapped.
    /// - Throws: ``DataKeyError/missing`` when none is kept, ``DataKeyError/cannotUnwrap`` when
    ///   the kept one doesn't open with this device's key, ``DataKeyError/locked`` before the
    ///   device's first unlock, or ``DataKeyError/failure``.
    func dataKey() throws(DataKeyError) -> DataKey

    /// Makes a data key and keeps it, wrapped to this device's key, which is made too when there is
    /// none yet.
    ///
    /// Call it only when ``dataKey()`` finds none and nothing was sealed under an earlier key: a
    /// new key can't open what an old one sealed.
    ///
    /// - Returns: The new key.
    /// - Throws: ``DataKeyError/alreadyExists`` when a data key is kept already, which stays,
    ///   ``DataKeyError/locked`` before the device's first unlock, or ``DataKeyError/failure`` when
    ///   the Keychain or the wrapping fails otherwise.
    func makeDataKey() throws(DataKeyError) -> DataKey
}

// HPKE with X-Wing (ML-KEM-768 and X25519 combined) rather than either alone: the wrapped key
// stays safe while either half holds, against a quantum computer that breaks X25519 or a flaw found
// in ML-KEM. The device's X-Wing key lives in the Keychain, as the Secure Enclave holds ML-KEM keys
// but no X-Wing one, and pairing an enclave ML-KEM key with an X25519 key by hand would be a
// hybrid of our own in place of the standard one.
// The envelope sits in the Keychain beside the device key, not beside the store: a copy of the
// store's files (a backup, a sync) then carries no key material at all, and the two items share one
// accessibility class and one fate when the app's Keychain items go.
struct _DataKeyStore: DataKeyStore {
    @ConstructorInjected(Container.envelopeEncryptionKeychain) private var keychain: Keychain

    func dataKey() throws(DataKeyError) -> DataKey {
        guard let envelope = try keychain.read(account: .dataKeyAccount) else { throw .missing }
        guard let seed = try keychain.read(account: .deviceKeyAccount) else { throw .cannotUnwrap }
        do {
            let deviceKey = try XWingMLKEM768X25519.PrivateKey(seedRepresentation: seed, publicKey: nil)
            guard let wrapped = WrappedDataKey(envelope) else { throw DataKeyError.cannotUnwrap }
            var recipient = try HPKE.Recipient(
                privateKey: deviceKey,
                ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
                info: .wrappingInfo(version: wrapped.version),
                encapsulatedKey: wrapped.encapsulatedKey
            )
            let bytes = try recipient.open(wrapped.ciphertext)
            guard bytes.count == SymmetricKeySize.bits256.bitCount / 8 else { throw DataKeyError.cannotUnwrap }
            return DataKey(SymmetricKey(data: bytes))
        } catch {
            throw .cannotUnwrap
        }
    }

    func makeDataKey() throws(DataKeyError) -> DataKey {
        let deviceKey = try deviceKey()
        let dataKey = DataKey()
        let envelope: Data
        do {
            var sender = try HPKE.Sender(
                recipientKey: deviceKey.publicKey,
                ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
                info: .wrappingInfo(version: WrappedDataKey.version)
            )
            let ciphertext = try dataKey.symmetricKey.withUnsafeBytes { try sender.seal(Data($0)) }
            envelope = WrappedDataKey(encapsulatedKey: sender.encapsulatedKey, ciphertext: ciphertext).envelope
        } catch {
            throw .failure
        }
        try keychain.keep(envelope, account: .dataKeyAccount)
        return dataKey
    }

    // Made once and kept: a data key wrapped to it is lost with it, so it is never made over one
    // already kept.
    /// This device's X-Wing key: the one kept, else a new one, kept before it is returned.
    private func deviceKey() throws(DataKeyError) -> XWingMLKEM768X25519.PrivateKey {
        if let seed = try keychain.read(account: .deviceKeyAccount) {
            do {
                return try XWingMLKEM768X25519.PrivateKey(seedRepresentation: seed, publicKey: nil)
            } catch {
                throw .cannotUnwrap
            }
        }
        let made: XWingMLKEM768X25519.PrivateKey
        do {
            made = try XWingMLKEM768X25519.PrivateKey.generate()
        } catch {
            throw .failure
        }
        try keychain.keep(made.seedRepresentation, account: .deviceKeyAccount)
        return made
    }
}

// A fixed layout with no framing to parse leniently: every byte after the version is the
// encapsulated key's or the ciphertext's, both of which HPKE authenticates, and the version is
// bound into HPKE's `info`, so any change to the kept bytes fails to open, and an envelope can't
// be read under a layout it wasn't sealed for.
/// A data key sealed by HPKE to a device's X-Wing key: the encapsulated key and the ciphertext.
private struct WrappedDataKey {
    /// The bytes X-Wing encapsulates a shared secret in: ML-KEM-768's 1,088 and X25519's 32.
    static let encapsulatedKeyCount = 1_120
    /// The layout version envelopes are written in, their first byte.
    static let version: UInt8 = 1

    /// The envelope's layout version.
    let version: UInt8
    let encapsulatedKey: Data
    let ciphertext: Data

    /// A wrapped key laid out in the current ``version``.
    init(encapsulatedKey: Data, ciphertext: Data) {
        version = Self.version
        self.encapsulatedKey = encapsulatedKey
        self.ciphertext = ciphertext
    }

    /// The wrapped key `envelope` holds, or nil when it isn't laid out as ``envelope`` lays one out.
    init?(_ envelope: Data) {
        let bytes = [UInt8](envelope)
        guard bytes.count > 1 + Self.encapsulatedKeyCount, bytes[0] == Self.version else { return nil }
        version = bytes[0]
        encapsulatedKey = Data(bytes[1 ... Self.encapsulatedKeyCount])
        ciphertext = Data(bytes[(1 + Self.encapsulatedKeyCount)...])
    }

    /// The version, the encapsulated key, then the ciphertext.
    var envelope: Data {
        Data([version]) + encapsulatedKey + ciphertext
    }
}

extension Keychain {
    /// The bytes kept for `account`, with the Keychain's errors as the data key store's.
    fileprivate func read(account: String) throws(DataKeyError) -> Data? {
        do {
            return try data(account: account)
        } catch {
            throw DataKeyError(error)
        }
    }

    /// Keeps `data` for `account`, with the Keychain's errors as the data key store's.
    fileprivate func keep(_ data: Data, account: String) throws(DataKeyError) {
        do {
            try add(data, account: account)
        } catch {
            throw DataKeyError(error)
        }
    }
}

extension DataKeyError {
    /// What `error` means to a caller of the data key store.
    fileprivate init(_ error: KeychainError) {
        switch error {
        case .duplicateItem: self = .alreadyExists
        case .interactionNotAllowed: self = .locked
        case .failure: self = .failure
        }
    }
}

extension String {
    /// The Keychain account that holds the wrapped data key.
    fileprivate static let dataKeyAccount = "dataKey"
    /// The Keychain account that holds this device's X-Wing key, as its 32-byte seed.
    fileprivate static let deviceKeyAccount = "deviceKey"
}

extension Data {
    /// HPKE's `info` for wrapping a data key in an envelope of layout `version`, which binds the
    /// wrapping to this use and to that layout.
    fileprivate static func wrappingInfo(version: UInt8) -> Data {
        Data("EnvelopeEncryption data key".utf8) + Data([version])
    }
}

extension Container {
    // Unique: the store holds nothing but the Keychain seam, and every call reads the Keychain.
    /// The data key store the pressure history, and every other sealed record, asks.
    ///
    /// Tests register a `MockDataKeyStore`.
    public static let dataKeyStore = Factory { _DataKeyStore() as DataKeyStore }
}
