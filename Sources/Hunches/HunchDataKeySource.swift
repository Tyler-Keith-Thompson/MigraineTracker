import DependencyInjection
import EnvelopeEncryption
import Foundation

// This file repeats the migraine log's few lines for the same job rather than share them: the stores
// keep different records, and a module each imported for these lines would couple services that
// otherwise know nothing of each other. Each asks the one data key DataKeyStore keeps, so every
// health record is sealed under one key.
/// Where the store gets the key its hunches are sealed under.
protocol HunchDataKeySource: Sendable {
    /// The key to seal and open the store's hunches with.
    ///
    /// - Parameters:
    ///   - sealedHunchesExist: Whether the store holds hunches sealed already, which a new key
    ///     couldn't open.
    ///   - purpose: What the store is opened for, which decides whether a key may be made while the
    ///     ``/EnvelopeEncryption/DataKeyCreationGate`` is held.
    /// - Throws: ``HunchStoreError/missingDataKey`` when sealed hunches exist and no key is kept,
    ///   ``HunchStoreError/cannotUnwrapDataKey`` when the kept key doesn't open with this device's
    ///   key, or ``HunchStoreError/dataKeyUnavailable`` when the key can't be read or made
    ///   otherwise.
    func dataKey(sealedHunchesExist: Bool, for purpose: DataKeyCreationGate.Purpose) throws(HunchStoreError) -> DataKey

    /// The held key whose ``/EnvelopeEncryption/DataKey/identifier`` is `identifier`, to open a hunch
    /// sealed under a key other than the one ``dataKey(sealedHunchesExist:for:)`` gives.
    ///
    /// - Throws: ``HunchStoreError/wrongDataKey`` when no key with that identifier is held,
    ///   ``HunchStoreError/cannotUnwrapDataKey`` when the kept keys don't open with this device's
    ///   key, or ``HunchStoreError/dataKeyUnavailable`` when they can't be read otherwise.
    func dataKey(identifiedBy identifier: Data) throws(HunchStoreError) -> DataKey

    /// The key ``dataKey(sealedHunchesExist:for:)`` gives when one is held, never making one.
    ///
    /// - Returns: The key, or nil when none is kept.
    /// - Throws: ``HunchStoreError/cannotUnwrapDataKey`` when the kept key doesn't open with this
    ///   device's key, or ``HunchStoreError/dataKeyUnavailable`` when it can't be read otherwise.
    func heldDataKey() throws(HunchStoreError) -> DataKey?
}

// A store in memory dies with the process, and its key with it, so the Keychain isn't asked: the
// default store then needs no Keychain, in tests and previews alike.
/// A key made with the store and gone with it, for a store kept in memory.
struct EphemeralDataKey: HunchDataKeySource {
    private let key = DataKey()

    func dataKey(sealedHunchesExist: Bool, for purpose: DataKeyCreationGate.Purpose) throws(HunchStoreError) -> DataKey {
        key
    }

    func dataKey(identifiedBy identifier: Data) throws(HunchStoreError) -> DataKey {
        guard identifier == key.identifier else { throw .wrongDataKey }
        return key
    }

    func heldDataKey() throws(HunchStoreError) -> DataKey? {
        key
    }
}

/// The data key kept in the Keychain, for a store kept in a file; made the first time, while the
/// store holds nothing sealed under an earlier one.
struct KeychainDataKey: HunchDataKeySource {
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore

    func dataKey(sealedHunchesExist: Bool, for purpose: DataKeyCreationGate.Purpose) throws(HunchStoreError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey()
        } catch .missing {
            // Never a new key over sealed hunches: they would stay sealed under the lost one.
            guard !sealedHunchesExist else { throw .missingDataKey }
            do throws(DataKeyError) {
                return try dataKeyStore.makeDataKey(for: purpose)
            } catch .alreadyExists {
                // Another store made it between the read above and this call, as they can on the
                // first launch: it is the one key, so read it rather than fail the first save.
                do throws(DataKeyError) {
                    return try dataKeyStore.dataKey()
                } catch {
                    throw HunchStoreError(error)
                }
            } catch {
                throw HunchStoreError(error)
            }
        } catch {
            throw HunchStoreError(error)
        }
    }

    func dataKey(identifiedBy identifier: Data) throws(HunchStoreError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey(identifiedBy: identifier)
        } catch .missing {
            throw .wrongDataKey
        } catch {
            throw HunchStoreError(error)
        }
    }

    func heldDataKey() throws(HunchStoreError) -> DataKey? {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey()
        } catch .missing {
            return nil
        } catch {
            throw HunchStoreError(error)
        }
    }
}

extension HunchStoreError {
    // An unwrap failure apart from the rest: it comes from what the Keychain holds, which no later
    // call changes, where a locked or failing Keychain can come right.
    /// What `error`, from reading or making the data key, means to the store.
    fileprivate init(_ error: DataKeyError) {
        switch error {
        case .cannotUnwrap: self = .cannotUnwrapDataKey
        case .missing, .alreadyExists, .locked, .awaitingSharedKey, .failure: self = .dataKeyUnavailable
        }
    }
}
