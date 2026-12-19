import CryptoKit
import DependencyInjection
import Foundation
import Mockable

/// Where the data keys live: in the Keychain, wrapped to this device's key, never in the clear.
///
/// A device usually holds one key. It holds more once two of the person's devices that each made
/// their own share them: every record sealed under any of them still opens, and new ones are
/// sealed under the current key, which every device holding the same keys picks alike.
@Mockable
public protocol DataKeyStore: Sendable {
    /// The key new records are sealed under: of the keys held, the one whose identifier comes
    /// first, byte by byte.
    ///
    /// - Returns: The key, unwrapped.
    /// - Throws: ``DataKeyError/missing`` when none is kept, ``DataKeyError/cannotUnwrap`` when a
    ///   kept one doesn't open with this device's key, ``DataKeyError/locked`` before the device's
    ///   first unlock, or ``DataKeyError/failure``.
    func dataKey() throws(DataKeyError) -> DataKey

    /// The held key whose ``DataKey/identifier`` is `identifier`: the one a record names when it
    /// was sealed under a key other than the current one.
    ///
    /// - Throws: ``DataKeyError/missing`` when no key with that identifier is kept, and what
    ///   ``dataKey()`` throws otherwise.
    func dataKey(identifiedBy identifier: Data) throws(DataKeyError) -> DataKey

    /// Every key held, in the order of their identifiers: those this device shares with the
    /// person's other devices.
    ///
    /// - Throws: What ``dataKey()`` throws.
    func dataKeys() throws(DataKeyError) -> [DataKey]

    /// Makes a data key and keeps it, wrapped to this device's key, which is made too when there is
    /// none yet.
    ///
    /// Call it only when ``dataKey()`` finds none and nothing was sealed under an earlier key: a
    /// new key can't open what an old one sealed.
    ///
    /// - Parameter purpose: What the key is for: an entry the person logs makes one while the
    ///   ``DataKeyCreationGate`` is held, anything else waits.
    /// - Returns: The new key.
    /// - Throws: ``DataKeyError/awaitingSharedKey`` while the ``DataKeyCreationGate`` is held and
    ///   doesn't admit `purpose`, ``DataKeyError/alreadyExists`` when a data key is kept already, which stays,
    ///   ``DataKeyError/locked`` before the device's first unlock, or ``DataKeyError/failure`` when
    ///   the Keychain or the wrapping fails otherwise.
    func makeDataKey(for purpose: DataKeyCreationGate.Purpose) throws(DataKeyError) -> DataKey

    /// Keeps `dataKey`, received from another of the person's devices, beside the keys held,
    /// wrapped to this device's key; does nothing when a key with its identifier is held already.
    ///
    /// - Throws: ``DataKeyError/cannotUnwrap`` when a kept key doesn't open with this device's
    ///   key, ``DataKeyError/locked`` before the device's first unlock, or
    ///   ``DataKeyError/failure``; nothing is kept then.
    func keep(_ dataKey: DataKey) throws(DataKeyError)

    /// This device's X-Wing public key, which another device seals a data key to with
    /// ``DataKey/envelope(to:authenticating:)``; the device key is made and kept when there is none.
    ///
    /// - Throws: ``DataKeyError/cannotUnwrap`` when the kept device key can't be read as one,
    ///   ``DataKeyError/locked`` before the device's first unlock, or ``DataKeyError/failure``.
    func devicePublicKey() throws(DataKeyError) -> Data

    /// The data key in `envelope`, which another device sealed to this device's key with
    /// ``DataKey/envelope(to:authenticating:)``; not kept.
    ///
    /// - Parameters:
    ///   - envelope: The envelope.
    ///   - authenticatedData: The bytes it was sealed bound to.
    /// - Throws: ``DataKeyError/cannotUnwrap`` when this device has no key, or the envelope was
    ///   sealed to another device's key, with other authenticated data or in another layout, or was
    ///   changed since; ``DataKeyError/locked`` before the device's first unlock, or
    ///   ``DataKeyError/failure``.
    func unwrap(_ envelope: Data, authenticating authenticatedData: Data) throws(DataKeyError) -> DataKey
}

// HPKE with X-Wing (ML-KEM-768 and X25519 combined) rather than either alone: the wrapped key
// stays safe while either half holds, against a quantum computer that breaks X25519 or a flaw found
// in ML-KEM. The device's X-Wing key lives in the Keychain, as the Secure Enclave holds ML-KEM keys
// but no X-Wing one, and pairing an enclave ML-KEM key with an X25519 key by hand would be a
// hybrid of our own in place of the standard one.
// The envelopes sit in the Keychain beside the device key, not beside the store: a copy of the
// store's files (a backup, a sync) then carries no key material at all, and the items share one
// accessibility class and one fate when the app's Keychain items go.
// Each key is an item of its own, in numbered slots filled in turn ("dataKey", then "dataKey.1",
// ...), the first named as the one key always was, so a key kept by an earlier version is the
// first slot's. Rejected: one item holding every key, which the Keychain seam would have to update
// in place, where two writers can each add an item but can't both replace one.
struct _DataKeyStore: DataKeyStore {
    @ConstructorInjected(Container.envelopeEncryptionKeychain) private var keychain: Keychain
    @ConstructorInjected(Container.dataKeyCreationGate) private var creationGate: DataKeyCreationGate

    func dataKey() throws(DataKeyError) -> DataKey {
        try keyring().current
    }

    func dataKey(identifiedBy identifier: Data) throws(DataKeyError) -> DataKey {
        guard let key = try keyring().key(identifiedBy: identifier) else { throw .missing }
        return key
    }

    func dataKeys() throws(DataKeyError) -> [DataKey] {
        try keyring().all
    }

    func makeDataKey(for purpose: DataKeyCreationGate.Purpose) throws(DataKeyError) -> DataKey {
        guard creationGate.admits(purpose) else { throw .awaitingSharedKey }
        let deviceKey = try deviceKey()
        let dataKey = DataKey()
        try keychain.keep(try Self.envelope(of: dataKey, to: deviceKey), account: .dataKeyAccount(slot: 0))
        return dataKey
    }

    func keep(_ dataKey: DataKey) throws(DataKeyError) {
        let deviceKey = try deviceKey()
        let envelope = try Self.envelope(of: dataKey, to: deviceKey)
        for slot in 0 ..< Self.slotCount {
            if let held = try heldKey(inSlot: slot, openedWith: deviceKey) {
                guard held.identifier != dataKey.identifier else { return }
                continue
            }
            do throws(DataKeyError) {
                try keychain.keep(envelope, account: .dataKeyAccount(slot: slot))
                return
            } catch .alreadyExists {
                // Another call filled the slot since it was read: the key it holds may be this one.
                if try heldKey(inSlot: slot, openedWith: deviceKey)?.identifier == dataKey.identifier { return }
            }
        }
        throw .failure
    }

    func devicePublicKey() throws(DataKeyError) -> Data {
        try deviceKey().publicKey.rawRepresentation
    }

    func unwrap(_ envelope: Data, authenticating authenticatedData: Data) throws(DataKeyError) -> DataKey {
        guard let seed = try keychain.read(account: .deviceKeyAccount) else { throw .cannotUnwrap }
        return try DataKey.unwrapped(envelope, with: Self.privateKey(seed), for: .sharing, authenticating: authenticatedData)
    }

    /// Every key held, unwrapped.
    ///
    /// - Throws: ``DataKeyError/missing`` when none is, ``DataKeyError/cannotUnwrap`` when one
    ///   doesn't open with this device's key or there is no device key, or the Keychain's errors.
    private func keyring() throws(DataKeyError) -> DataKeyring {
        guard let first = try keychain.read(account: .dataKeyAccount(slot: 0)) else { throw .missing }
        guard let seed = try keychain.read(account: .deviceKeyAccount) else { throw .cannotUnwrap }
        let deviceKey = try Self.privateKey(seed)
        var keys = [try DataKey.unwrapped(first, with: deviceKey, for: .thisDevice, authenticating: nil)]
        for slot in 1 ..< Self.slotCount {
            guard let key = try heldKey(inSlot: slot, openedWith: deviceKey) else { break }
            keys.append(key)
        }
        return try DataKeyring(keys)
    }

    /// The key kept in `slot`, unwrapped, or nil when the slot is empty.
    private func heldKey(inSlot slot: Int, openedWith deviceKey: XWingMLKEM768X25519.PrivateKey) throws(DataKeyError) -> DataKey? {
        guard let envelope = try keychain.read(account: .dataKeyAccount(slot: slot)) else { return nil }
        return try DataKey.unwrapped(envelope, with: deviceKey, for: .thisDevice, authenticating: nil)
    }

    // Made once and kept: a data key wrapped to it is lost with it, so it is never made over one
    // already kept.
    /// This device's X-Wing key: the one kept, else a new one, kept before it is returned.
    private func deviceKey() throws(DataKeyError) -> XWingMLKEM768X25519.PrivateKey {
        if let seed = try keychain.read(account: .deviceKeyAccount) {
            return try Self.privateKey(seed)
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

    /// The device key whose seed is `seed`.
    ///
    /// - Throws: ``DataKeyError/cannotUnwrap`` when `seed` isn't one.
    private static func privateKey(_ seed: Data) throws(DataKeyError) -> XWingMLKEM768X25519.PrivateKey {
        do {
            return try XWingMLKEM768X25519.PrivateKey(seedRepresentation: seed, publicKey: nil)
        } catch {
            throw .cannotUnwrap
        }
    }

    /// `dataKey` wrapped to `deviceKey`, to keep in the Keychain.
    ///
    /// - Throws: ``DataKeyError/failure`` when HPKE refuses to seal.
    private static func envelope(of dataKey: DataKey, to deviceKey: XWingMLKEM768X25519.PrivateKey) throws(DataKeyError) -> Data {
        do {
            return try dataKey.wrapped(to: deviceKey.publicKey, for: .thisDevice, authenticating: nil)
        } catch {
            throw .failure
        }
    }

    // A bound, so a Keychain that answers neither with an item nor with room can't loop for ever.
    // Each slot holds a key one of the person's devices made, and a person has a few devices.
    /// How many keys a device holds at most.
    private static let slotCount = 64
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
    /// The Keychain account that holds the wrapped data key in `slot`: the first is "dataKey", the
    /// account the one key was always kept under.
    fileprivate static func dataKeyAccount(slot: Int) -> String {
        slot == 0 ? "dataKey" : "dataKey.\(slot)"
    }

    /// The Keychain account that holds this device's X-Wing key, as its 32-byte seed.
    fileprivate static let deviceKeyAccount = "deviceKey"
}

extension Container {
    // Unique: the store holds nothing but its seams, and every call reads the Keychain.
    /// The data key store the pressure history, and every other sealed record, asks.
    ///
    /// Tests register a `MockDataKeyStore`.
    public static let dataKeyStore = Factory { _DataKeyStore() as DataKeyStore }
}
