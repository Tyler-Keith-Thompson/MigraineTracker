import CryptoKit
import Foundation

// A fixed layout with no framing to parse leniently: every byte after the version is the
// encapsulated key's or the ciphertext's, both of which HPKE authenticates, and the version is
// bound into HPKE's `info`, so any change to the kept bytes fails to open, and an envelope can't
// be read under a layout it wasn't sealed for.
// One layout for both uses, told apart by HPKE's `info` (WrappingPurpose): an envelope this device
// keeps in its Keychain never opens as one another device sent, nor the other way round.
/// A data key sealed by HPKE to a device's X-Wing key: the encapsulated key and the ciphertext.
struct WrappedDataKey {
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

/// What an envelope is for, bound into HPKE's `info` with the layout's version.
enum WrappingPurpose {
    /// Kept in this device's Keychain, wrapped to its own key.
    case thisDevice
    /// Sent to another of the person's devices, wrapped to that device's key.
    case sharing

    /// HPKE's `info` for wrapping a data key for this purpose in an envelope of layout `version`.
    func info(version: UInt8) -> Data {
        switch self {
        case .thisDevice: Data("EnvelopeEncryption data key".utf8) + Data([version])
        case .sharing: Data("EnvelopeEncryption shared data key".utf8) + Data([version])
        }
    }
}

extension DataKey {
    // The Keychain's envelopes are sealed and opened with no authenticated data, as they always
    // were: HPKE's empty default, so the key kept by an earlier version opens unchanged.
    /// This key in an envelope to `recipient`, for `purpose`, bound to `authenticatedData` when
    /// there is any.
    ///
    /// - Throws: Whatever HPKE throws when it can't seal.
    func wrapped(
        to recipient: XWingMLKEM768X25519.PublicKey,
        for purpose: WrappingPurpose,
        authenticating authenticatedData: Data?
    ) throws -> Data {
        var sender = try HPKE.Sender(
            recipientKey: recipient,
            ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
            info: purpose.info(version: WrappedDataKey.version)
        )
        let message = symmetricKey.withUnsafeBytes { Data($0) }
        let ciphertext = if let authenticatedData {
            try sender.seal(message, authenticating: authenticatedData)
        } else {
            try sender.seal(message)
        }
        return WrappedDataKey(encapsulatedKey: sender.encapsulatedKey, ciphertext: ciphertext).envelope
    }

    /// The key `envelope` holds, opened with `deviceKey` for `purpose` and checked against
    /// `authenticatedData` when there is any.
    ///
    /// - Throws: ``DataKeyError/cannotUnwrap`` when the envelope isn't laid out as one, was sealed
    ///   to another key, for another purpose or with other authenticated data, was changed since,
    ///   or holds anything but a 256-bit key.
    static func unwrapped(
        _ envelope: Data,
        with deviceKey: XWingMLKEM768X25519.PrivateKey,
        for purpose: WrappingPurpose,
        authenticating authenticatedData: Data?
    ) throws(DataKeyError) -> DataKey {
        do {
            guard let wrapped = WrappedDataKey(envelope) else { throw DataKeyError.cannotUnwrap }
            var recipient = try HPKE.Recipient(
                privateKey: deviceKey,
                ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
                info: purpose.info(version: wrapped.version),
                encapsulatedKey: wrapped.encapsulatedKey
            )
            let bytes = if let authenticatedData {
                try recipient.open(wrapped.ciphertext, authenticating: authenticatedData)
            } else {
                try recipient.open(wrapped.ciphertext)
            }
            guard bytes.count == SymmetricKeySize.bits256.bitCount / 8 else { throw DataKeyError.cannotUnwrap }
            return DataKey(SymmetricKey(data: bytes))
        } catch {
            throw .cannotUnwrap
        }
    }

    /// This key in an envelope only the device whose X-Wing public key is `recipient` can open,
    /// bound to `authenticatedData`: what one of the person's devices sends another.
    ///
    /// HPKE with X-Wing (ML-KEM-768 and X25519 combined), so the envelope stays closed while either
    /// half holds.
    ///
    /// - Parameters:
    ///   - recipient: The receiving device's X-Wing public key, as its
    ///     ``DataKeyStore/devicePublicKey()`` gave it.
    ///   - authenticatedData: Bytes kept in the clear beside the envelope, such as whom it is for
    ///     and which key it holds: it opens only with the same ones.
    /// - Returns: The envelope, which ``DataKeyStore/unwrap(_:authenticating:)`` opens on that
    ///   device.
    /// - Throws: ``SealingError/cannotSeal`` when `recipient` isn't an X-Wing public key, or HPKE
    ///   refuses to seal.
    public func envelope(to recipient: Data, authenticating authenticatedData: Data) throws(SealingError) -> Data {
        do {
            return try wrapped(
                to: XWingMLKEM768X25519.PublicKey(rawRepresentation: recipient),
                for: .sharing,
                authenticating: authenticatedData
            )
        } catch {
            throw .cannotSeal
        }
    }
}
