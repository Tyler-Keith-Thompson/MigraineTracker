import DependencyInjection
import EnvelopeEncryption

// This file, FileProtection.swift and the store's handle repeat PressureHistory's few lines for the
// same jobs rather than share them: the two stores keep different records, and a module both
// imported for these lines would couple two services that otherwise know nothing of each other.
// Both ask the one data key DataKeyStore keeps, so every health record is sealed under one key.
/// Where a store gets the key its entries are sealed under.
protocol MigraineLogDataKeySource: Sendable {
    /// The key to seal and open the store's entries with.
    ///
    /// - Parameter sealedEntriesExist: Whether the store holds entries sealed already, which a new
    ///   key couldn't open.
    /// - Throws: ``MigraineLogError/missingDataKey`` when sealed entries exist and no key is kept,
    ///   ``MigraineLogError/cannotUnwrapDataKey`` when the kept key doesn't open with this device's
    ///   key, or ``MigraineLogError/dataKeyUnavailable`` when the key can't be read or made
    ///   otherwise.
    func dataKey(sealedEntriesExist: Bool) throws(MigraineLogError) -> DataKey
}

// A store in memory dies with the process, and its key with it, so the Keychain isn't asked: the
// default store then needs no Keychain, in tests and previews alike.
/// A key made with the store and gone with it, for a store kept in memory.
struct EphemeralDataKey: MigraineLogDataKeySource {
    private let key = DataKey()

    func dataKey(sealedEntriesExist: Bool) throws(MigraineLogError) -> DataKey {
        key
    }
}

/// The data key kept in the Keychain, for a store kept in a file; made the first time, while no
/// store holds anything sealed under an earlier one.
struct KeychainDataKey: MigraineLogDataKeySource {
    @ConstructorInjected(Container.dataKeyStore) private var dataKeyStore: DataKeyStore

    func dataKey(sealedEntriesExist: Bool) throws(MigraineLogError) -> DataKey {
        do throws(DataKeyError) {
            return try dataKeyStore.dataKey()
        } catch .missing {
            // Never a new key over sealed entries: they would stay sealed under the lost one, and
            // the new entries beside them would look like a whole log that isn't.
            guard !sealedEntriesExist else { throw .missingDataKey }
            do throws(DataKeyError) {
                return try dataKeyStore.makeDataKey()
            } catch .alreadyExists {
                // The other store made it between the read above and this call, as both can on the
                // first launch: it is the one key, so read it rather than fail the first save.
                do throws(DataKeyError) {
                    return try dataKeyStore.dataKey()
                } catch {
                    throw MigraineLogError(error)
                }
            } catch {
                throw MigraineLogError(error)
            }
        } catch {
            throw MigraineLogError(error)
        }
    }
}

extension MigraineLogError {
    // An unwrap failure apart from the rest: it comes from what the Keychain holds, which no later
    // call changes, where a locked or failing Keychain can come right.
    /// What `error`, from reading or making the data key, means to the store.
    fileprivate init(_ error: DataKeyError) {
        switch error {
        case .cannotUnwrap: self = .cannotUnwrapDataKey
        case .missing, .alreadyExists, .locked, .failure: self = .dataKeyUnavailable
        }
    }
}
