import DependencyInjection
import EnvelopeEncryption
import Foundation

// These few lines repeat MigraineLog's MigraineLogDataKeySource rather than share them: a module
// both imported for them would couple the store of the model to the migraine log's. Both ask the one
// data key DataKeyStore keeps, so every health record is sealed under one key.
/// Where the model store gets the key it seals the model under.
protocol MigraineModelDataKeySource: Sendable {
    /// The key to seal and open the model with.
    ///
    /// - Parameter sealedModelExists: Whether a sealed model is kept already, which a new key
    ///   couldn't open.
    /// - Throws: ``MigraineModelStoreError/missingDataKey`` when a sealed model exists and no key is
    ///   kept, ``MigraineModelStoreError/cannotUnwrapDataKey`` when the kept key doesn't open with
    ///   this device's key, or ``MigraineModelStoreError/dataKeyUnavailable`` when the key can't be
    ///   read or made otherwise.
    func dataKey(sealedModelExists: Bool) throws(MigraineModelStoreError) -> DataKey

    /// The held key whose ``/EnvelopeEncryption/DataKey/identifier`` is `identifier`, to open a model
    /// sealed under a key other than the one ``dataKey(sealedModelExists:)`` gives.
    ///
    /// - Throws: ``MigraineModelStoreError/wrongDataKey`` when no key with that identifier is held,
    ///   ``MigraineModelStoreError/cannotUnwrapDataKey`` when the kept keys don't open with this device's
    ///   key, or ``MigraineModelStoreError/dataKeyUnavailable`` when they can't be read otherwise.
    func dataKey(identifiedBy identifier: Data) throws(MigraineModelStoreError) -> DataKey
}

// A model kept in memory dies with the process, and its key with it, so the Keychain isn't asked.
/// A key made with the store and gone with it, for a store kept in memory.
struct EphemeralDataKey: MigraineModelDataKeySource {
    private let key = DataKey()

    func dataKey(sealedModelExists: Bool) throws(MigraineModelStoreError) -> DataKey {
        key
    }

    func dataKey(identifiedBy identifier: Data) throws(MigraineModelStoreError) -> DataKey {
        guard identifier == key.identifier else { throw .wrongDataKey }
        return key
    }
}

/// The data key kept in the Keychain, for a model kept in a file; made the first time, while no
/// model is sealed under an earlier one.
struct KeychainDataKey: MigraineModelDataKeySource {
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore

    func dataKey(sealedModelExists: Bool) throws(MigraineModelStoreError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey()
        } catch .missing {
            guard !sealedModelExists else { throw .missingDataKey }
            do throws(DataKeyError) {
                return try dataKeyStore.makeDataKey(for: .background)
            } catch .alreadyExists {
                // Another store made it between the read above and this call: it is the one key.
                do throws(DataKeyError) {
                    return try dataKeyStore.dataKey()
                } catch {
                    throw MigraineModelStoreError(error)
                }
            } catch {
                throw MigraineModelStoreError(error)
            }
        } catch {
            throw MigraineModelStoreError(error)
        }
    }

    func dataKey(identifiedBy identifier: Data) throws(MigraineModelStoreError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey(identifiedBy: identifier)
        } catch .missing {
            throw .wrongDataKey
        } catch {
            throw MigraineModelStoreError(error)
        }
    }
}

extension MigraineModelStoreError {
    /// What `error`, from reading or making the data key, means to the store.
    fileprivate init(_ error: DataKeyError) {
        switch error {
        case .cannotUnwrap: self = .cannotUnwrapDataKey
        case .missing, .alreadyExists, .locked, .awaitingSharedKey, .failure: self = .dataKeyUnavailable
        }
    }
}
